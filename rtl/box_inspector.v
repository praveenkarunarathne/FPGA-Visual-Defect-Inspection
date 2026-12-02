// =============================================================================
// box_inspector.v - the "brain" of the project. Runs fully on the FPGA.
//
// FPGA-Based Visual Defect Inspection Using Sobel Edge Detection and
// Reference-Image Comparison  (size / position tolerant version)
//
// Steps (one state machine, ~262 000 clock cycles = 2.62 ms at 100 MHz):
//   S_SOBEL : 3x3 Sobel on every pixel of the 128x128 gray image -> 1-bit edge map
//             (also row projection  -> ymin / ymax)
//   S_COL   : column projection of the edge map -> xmin / xmax   (bounding box)
//   S_DIV   : reciprocal 2^21/w and 2^21/h with a 22-step divider
//   S_NORM  : scale the box area onto a 32x32 grid (size + position removed)
//   S_TDIL  : grow the test grid by T_MISS cells   (tolerance)
//   S_RDIL  : grow the reference grid by T_EXTRA cells
//   S_CMP   : missing = ref AND NOT grown(test)   extra = test AND NOT grown(ref)
//   S_DECIDE: PASS / DEFECT + reason code
// A reference image ('R' packet) goes S_SOBEL..S_NORM, then the grid is stored
// as the new reference (S_COPY).  The bit-exact Python copy is python/box_model.py
// =============================================================================
module box_inspector #(
    parameter MARGIN      = 4,
    parameter MIN_PROJ    = 4,
    parameter MIN_SIZE    = 24,
    parameter T_MISS      = 2,
    parameter T_EXTRA     = 5,
    parameter MISS_LIMIT  = 6,
    parameter EXTRA_LIMIT = 24
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        start,         // 1-clock pulse: inspect the image in gray RAM
    input  wire        is_ref_in,     // 1 = store this image as the new reference
    input  wire        load_ideal,    // 1-clock pulse: restore the built-in ideal box reference
    input  wire [1:0]  thr_mode,      // SW[1:0] Sobel threshold choice
    input  wire        square_mode,   // SW[2] also demand width ~= height
    input  wire [7:0]  mean_in,       // average brightness (from the loader)
    // gray image RAM read port (data arrives 1 clock after the address)
    output reg  [13:0] g_addr,
    input  wire [7:0]  g_data,
    // edge-map RAM port A
    output reg  [13:0] e_addr,
    output reg         e_we,
    output reg         e_wdata,
    input  wire        e_rdata,
    // status / results
    output wire        busy,
    output reg         done,          // 1-clock pulse when results are ready
    output reg  [7:0]  r_mean,
    output reg  [9:0]  r_thr,
    output reg  [6:0]  r_xmin, r_xmax, r_ymin, r_ymax,
    output reg  [10:0] r_missing, r_extra, r_cells,
    output reg  [14:0] r_edges,
    output reg         r_pass, r_found, r_size_ok, r_miss_ok, r_extra_ok,
    output reg         r_aspect_ok, r_square_mode, r_is_ref,
    output reg  [2:0]  r_reason,
    // grid rows for the VGA view
    input  wire [4:0]  v_row,
    output wire [31:0] v_test, v_rdil, v_ref, v_tdil
);
    localparam N = 128;
    localparam S_INIT = 4'd0,  S_IDLE = 4'd1, S_SOBEL = 4'd2, S_COL = 4'd3,
               S_SETUP = 4'd4, S_DIV = 4'd5,  S_NORM = 4'd6,  S_COPY = 4'd7,
               S_RDIL = 4'd8,  S_TDIL = 4'd9, S_CMP = 4'd10,  S_DECIDE = 4'd11;
    reg [3:0] state;
    assign busy = (state != S_IDLE);

    // ---------------- 32x32 grids (each row is a 32-bit word) ----------------
    reg [31:0] test [0:31];   // normalized edge grid of the new photo
    reg [31:0] refg [0:31];   // reference grid
    reg [31:0] tdil [0:31];   // test grown by T_MISS
    reg [31:0] rdil [0:31];   // reference grown by T_EXTRA
    assign v_test = test[v_row];
    assign v_rdil = rdil[v_row];
    assign v_ref  = refg[v_row];
    assign v_tdil = tdil[v_row];

    // ---------------- working registers ----------------
    reg [6:0]  x, y;          // pixel being processed in S_SOBEL
    reg [3:0]  k;             // 0..9 fetch/accumulate; 10..13 finalize pixel
    reg signed [12:0] gx_acc, gy_acc;
    reg [7:0]  mean;
    reg [9:0]  thr;
    reg [7:0]  rowcnt, colcnt;
    reg        xfound, yfound;
    reg [6:0]  xmin, xmax, ymin, ymax;
    reg [14:0] edges;
    reg [14:0] i;             // scan index 0..16384 for S_COL / S_NORM
    reg        pv;            // "pipeline valid": RAM data for pixel (px,py) arrives now
    reg [6:0]  px, py;
    reg [4:0]  dstep;         // divider step 21..0
    reg [7:0]  remw, remh;
    reg [21:0] rw, rh;        // rw = floor(2^21 / w)
    reg [4:0]  row;
    reg        is_ref, init_mode;
    reg [10:0] missing, extra, cells;

    wire [7:0] w = {1'b0, xmax} - {1'b0, xmin} + 8'd1;   // box width  (pixels)
    wire [7:0] h = {1'b0, ymax} - {1'b0, ymin} + 8'd1;   // box height (pixels)

    // ---------------- Sobel: neighbour address + weights ----------------
    // k = 0..8 asks the RAM for neighbour k (row by row, top-left first).
    // The value arrives one clock later (k = 1..9) and is multiplied by the
    // Sobel weights:   Gx = [-1 0 +1; -2 0 +2; -1 0 +1]   Gy = [-1 -2 -1; 0 0 0; +1 +2 +1]
    reg [6:0] nx, ny;
    always @* begin
        case (k)
            4'd0, 4'd3, 4'd6: nx = x - 7'd1;
            4'd2, 4'd5, 4'd8: nx = x + 7'd1;
            default:          nx = x;
        endcase
        case (k)
            4'd0, 4'd1, 4'd2: ny = y - 7'd1;
            4'd6, 4'd7, 4'd8: ny = y + 7'd1;
            default:          ny = y;
        endcase
    end

    wire signed [12:0] d1 = {5'd0, g_data};        // pixel value as signed number
    wire signed [12:0] d2 = {4'd0, g_data, 1'b0};  // 2 x pixel
    reg  signed [12:0] gx_n, gy_n;                 // accumulator + this neighbour
    always @* begin
        gx_n = gx_acc; gy_n = gy_acc;
        case (k)                                    // data of neighbour k-1 is on g_data
            4'd1: begin gx_n = gx_acc - d1; gy_n = gy_acc - d1; end   // top-left
            4'd2: begin                     gy_n = gy_acc - d2; end   // top
            4'd3: begin gx_n = gx_acc + d1; gy_n = gy_acc - d1; end   // top-right
            4'd4: begin gx_n = gx_acc - d2;                     end   // left
            4'd6: begin gx_n = gx_acc + d2;                     end   // right
            4'd7: begin gx_n = gx_acc - d1; gy_n = gy_acc + d1; end   // bottom-left
            4'd8: begin                     gy_n = gy_acc + d2; end   // bottom
            4'd9: begin gx_n = gx_acc + d1; gy_n = gy_acc + d1; end   // bottom-right
            default: ;
        endcase
    end
    // Finalize a Sobel pixel in separate cycles after neighbour 8 arrives.
    reg [12:0] abs_gx_q, abs_gy_q;
    reg [13:0] mag_q;
    reg edge_px;
    wire in_area = (x >= MARGIN) && (x <= N-1-MARGIN) && (y >= MARGIN) && (y <= N-1-MARGIN);
    wire [7:0] rowcnt_n = rowcnt + edge_px;

    // ---------------- RAM address multiplexer ----------------
    always @* begin
        g_addr  = {ny, nx};
        e_we    = 1'b0;
        e_wdata = edge_px;
        case (state)
            S_SOBEL: begin e_addr = {y, x}; e_we = (k == 4'd13); end
            S_COL:   e_addr = {i[6:0], i[13:7]};     // column-major: x = i[13:7], y = i[6:0]
            default: e_addr = i[13:0];                 // row-major
        endcase
    end

    // ---------------- normalization (S_NORM) ----------------
    // Stage 1: subtract bounds, qualify the RAM pixel.
    // Stage 2: multiply by reciprocal. Stage 3: decode row and bit mask.
    // Stage 4 (S_NORM below): update one static row, after pipeline drain.
    reg [6:0] norm_dx, norm_dy;
    reg norm_v1, norm_v2;
    reg [28:0] norm_pgx, norm_pgy;
    reg [31:0] norm_rows, norm_mask;
    wire inside_box = (px >= xmin) && (px <= xmax) && (py >= ymin) && (py <= ymax);
    always @(posedge clk) begin
        if (rst || state != S_NORM) begin
            norm_v1 <= 0; norm_v2 <= 0; norm_rows <= 0;
        end else begin
            norm_dx <= px - xmin;
            norm_dy <= py - ymin;
            norm_v1 <= pv && e_rdata && inside_box;
            norm_pgx <= norm_dx * rw;
            norm_pgy <= norm_dy * rh;
            norm_v2 <= norm_v1;
            norm_rows <= norm_v2 ? (32'b1 << norm_pgy[20:16]) : 32'd0;
            norm_mask <= 32'b1 << norm_pgx[20:16];
        end
    end

    // ---------------- dilation ("grow by r cells") ----------------
    function [31:0] hdil;                           // grow left/right
        input [31:0] r; input [2:0] rad;
        integer d;
        begin
            hdil = r;
            for (d = 1; d <= 6; d = d + 1)
                if (d <= rad) hdil = hdil | (r << d) | (r >> d);
        end
    endfunction
    reg [31:0] rdil_row, tdil_row;                  // grow up/down as well
    integer dd, yy;
    always @* begin
        rdil_row = 32'd0; tdil_row = 32'd0;
        for (dd = -6; dd <= 6; dd = dd + 1) begin
            yy = $signed({1'b0, row}) + dd;
            if (yy >= 0 && yy < 32) begin
                if (dd <= T_EXTRA && dd >= -T_EXTRA) rdil_row = rdil_row | hdil(refg[yy], T_EXTRA);
                if (dd <= T_MISS  && dd >= -T_MISS ) tdil_row = tdil_row | hdil(test[yy], T_MISS);
            end
        end
    end

    function [5:0] popcount32;
        input [31:0] v;
        integer b;
        begin
            popcount32 = 0;
            for (b = 0; b < 32; b = b + 1) popcount32 = popcount32 + v[b];
        end
    endfunction
    wire [5:0] pc_miss  = popcount32(refg[row] & ~tdil[row]);
    wire [5:0] pc_extra = popcount32(test[row] & ~rdil[row]);
    wire [5:0] pc_cells = popcount32(test[row]);

    // ---------------- decision (combinational, latched in S_DECIDE) ----------------
    wire found     = xfound & yfound;
    wire size_ok   = found && (w >= MIN_SIZE) && (h >= MIN_SIZE);
    wire aspect_ok = (7 * w <= 8 * h) && (7 * h <= 8 * w);     // ratio between 0.875 and 1.143
    wire miss_ok   = (missing <= MISS_LIMIT);
    wire extra_ok  = (extra   <= EXTRA_LIMIT);
    reg [2:0] reason;
    always @* begin
        if      (!found)                        reason = 3'd1;  // no object
        else if (!size_ok)                      reason = 3'd2;  // too small
        else if (is_ref)                        reason = 3'd0;  // reference stored
        else if (!miss_ok)                      reason = 3'd3;  // missing part
        else if (!extra_ok)                     reason = 3'd4;  // extra lines / wrong shape
        else if (square_mode && !aspect_ok)     reason = 3'd5;  // not square
        else                                    reason = 3'd0;  // PASS
    end

    // ---------------- the state machine ----------------
    integer j;
    always @(posedge clk) begin
        done <= 1'b0;
        if (rst) begin
            state <= S_INIT;
            r_pass <= 0; r_found <= 0; r_size_ok <= 0; r_miss_ok <= 0; r_extra_ok <= 0;
            r_aspect_ok <= 0; r_square_mode <= 0; r_is_ref <= 0; r_reason <= 0;
            r_mean <= 0; r_thr <= 0; r_xmin <= 0; r_xmax <= 0; r_ymin <= 0; r_ymax <= 0;
            r_missing <= 0; r_extra <= 0; r_cells <= 0; r_edges <= 0;
            xmin <= 0; xmax <= 0; ymin <= 0; ymax <= 0; xfound <= 0; yfound <= 0;
            is_ref <= 0; init_mode <= 0; row <= 0; i <= 0; pv <= 0;
        end else case (state)
        // ---- load the ideal box (border of the 32x32 grid) as the reference ----
        S_INIT: begin
            for (j = 0; j < 32; j = j + 1) begin
                refg[j] <= (j == 0 || j == 31) ? 32'hFFFF_FFFF : 32'h8000_0001;
                test[j] <= 32'd0; tdil[j] <= 32'd0;
            end
            init_mode <= 1'b1; row <= 0; state <= S_RDIL;
        end
        S_IDLE: begin
            if (load_ideal) state <= S_INIT;
            else if (start) begin
                is_ref <= is_ref_in;
                mean <= mean_in;
                case (thr_mode)
                    2'd0: thr <= {2'd0, mean_in};
                    2'd1: thr <= {3'd0, mean_in[7:1]};
                    2'd2: thr <= {2'd0, mean_in} + {3'd0, mean_in[7:1]};
                    2'd3: thr <= {4'd0, mean_in[7:2]};
                endcase
                x <= 0; y <= 0; k <= 0; rowcnt <= 0; colcnt <= 0; edges <= 0;
                xfound <= 0; yfound <= 0; xmin <= 0; xmax <= 0; ymin <= 0; ymax <= 0;
                missing <= 0; extra <= 0; cells <= 0;
                state <= S_SOBEL;
            end
        end
        // ---- Sobel + row projection: 14 clocks per pixel ----
        S_SOBEL: begin
            if (k == 4'd0) begin gx_acc <= 0; gy_acc <= 0; end
            else if (k <= 4'd9) begin gx_acc <= gx_n; gy_acc <= gy_n; end
            if (k == 4'd10) begin
                abs_gx_q <= gx_acc[12] ? -gx_acc : gx_acc;
                abs_gy_q <= gy_acc[12] ? -gy_acc : gy_acc;
            end
            if (k == 4'd11) mag_q <= {1'b0, abs_gx_q} + {1'b0, abs_gy_q};
            if (k == 4'd12) edge_px <= in_area && (mag_q > {4'd0, thr});
            if (k != 4'd13) k <= k + 1;
            else begin                                   // pixel finished, edge bit written
                k <= 0;
                edges <= edges + edge_px;
                if (x == 7'd127) begin                   // end of a row
                    rowcnt <= 0;
                    if (rowcnt_n >= MIN_PROJ) begin
                        if (!yfound) ymin <= y;
                        yfound <= 1'b1; ymax <= y;
                    end
                    if (y == 7'd127) begin state <= S_COL; i <= 0; pv <= 0; end
                    y <= y + 1;
                end else rowcnt <= rowcnt_n;
                x <= x + 1;
            end
        end
        // ---- column projection (scan column by column) ----
        S_COL: begin
            pv <= (i < 15'd16384);
            px <= i[13:7]; py <= i[6:0];
            i  <= i + 1;
            if (pv) begin
                if (py == 7'd127) begin
                    colcnt <= 0;
                    if (colcnt + e_rdata >= MIN_PROJ) begin
                        if (!xfound) xmin <= px;
                        xfound <= 1'b1; xmax <= px;
                    end
                end else colcnt <= colcnt + e_rdata;
            end
            if (i == 15'd16384) state <= S_SETUP;
        end
        S_SETUP: begin
            for (j = 0; j < 32; j = j + 1) test[j] <= 32'd0;
            if (!found) begin xmin <= 0; xmax <= 0; ymin <= 0; ymax <= 0; end
            if (!size_ok) state <= S_DECIDE;
            else begin
                remw <= 0; remh <= 0; rw <= 0; rh <= 0; dstep <= 5'd21; state <= S_DIV;
            end
        end
        // ---- restoring division: rw = 2^21 / w, rh = 2^21 / h ----
        S_DIV: begin : div_blk
            reg [7:0] tw, th;
            tw = {remw[6:0], (dstep == 5'd21)};      // bring down the next numerator bit
            th = {remh[6:0], (dstep == 5'd21)};
            if (tw >= w) begin remw <= tw - w; rw[dstep] <= 1'b1; end else remw <= tw;
            if (th >= h) begin remh <= th - h; rh[dstep] <= 1'b1; end else remh <= th;
            if (dstep == 0) begin state <= S_NORM; i <= 0; pv <= 0; end
            else dstep <= dstep - 1;
        end
        // ---- scale the box onto the 32x32 grid ----
        S_NORM: begin
            pv <= (i < 15'd16384);
            px <= i[6:0]; py <= i[13:7];
            i  <= i + 1;
            for (j = 0; j < 32; j = j + 1)
                if (norm_rows[j]) test[j] <= test[j] | norm_mask;
            // Last RAM request at 16383; last grid write at 16387.
            if (i == 15'd16387) begin
                row <= 0;
                state <= is_ref ? S_COPY : S_TDIL;
            end
        end
        S_COPY: begin
            for (j = 0; j < 32; j = j + 1) refg[j] <= test[j];
            row <= 0; init_mode <= 1'b0; state <= S_RDIL;
        end
        S_RDIL: begin
            rdil[row] <= rdil_row;
            row <= row + 1;
            if (row == 5'd31) state <= init_mode ? S_IDLE : S_CMP;
        end
        S_TDIL: begin
            tdil[row] <= tdil_row;
            row <= row + 1;
            if (row == 5'd31) state <= S_CMP;
        end
        S_CMP: begin
            cells <= cells + pc_cells;
            if (!is_ref) begin
                missing <= missing + pc_miss;
                extra   <= extra + pc_extra;
            end
            row <= row + 1;
            if (row == 5'd31) state <= S_DECIDE;
        end
        S_DECIDE: begin
            r_mean <= mean; r_thr <= thr;
            r_xmin <= xmin; r_xmax <= xmax; r_ymin <= ymin; r_ymax <= ymax;
            r_missing <= missing; r_extra <= extra; r_cells <= cells; r_edges <= edges;
            r_found <= found; r_size_ok <= size_ok; r_miss_ok <= miss_ok;
            r_extra_ok <= extra_ok; r_aspect_ok <= aspect_ok;
            r_square_mode <= square_mode; r_is_ref <= is_ref;
            r_reason <= reason; r_pass <= (reason == 3'd0);
            done <= 1'b1;
            state <= S_IDLE;
        end
        default: state <= S_IDLE;
        endcase
    end
endmodule
