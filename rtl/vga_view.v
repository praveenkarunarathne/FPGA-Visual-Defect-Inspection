// vga_view.v - 640x480 @ 60 Hz picture of what the FPGA "sees".
//   Top bar    : green = PASS, red = DEFECT, blue = reference stored, gray = nothing yet
//   Left       : Sobel edge map (128x128 shown 3x) with the bounding box in yellow
//   Right top  : normalized 32x32 test grid  (white = edge, red = EXTRA cell)
//   Right low  : 32x32 reference grid        (green = matched, red = MISSING cell)
// Pixel clock 25 MHz = 100 MHz clock with a 1-in-4 enable.
module vga_view (
    input  wire        clk,
    input  wire        rst,
    output wire [13:0] e_addr,  input wire e_data,      // edge RAM port B
    output wire [4:0]  g_row,                           // grid row request
    input  wire [31:0] test_row, rdil_row, ref_row, tdil_row,
    input  wire [6:0]  xmin, xmax, ymin, ymax,
    input  wire        have_result, pass, is_ref,
    output reg  [3:0]  r, g, b,
    output reg         hs, vs
);
    reg [1:0] div;  reg [9:0] hc, vc;
    wire pix_en = (div == 2'd3);
    always @(posedge clk) begin
        if (rst) begin div <= 0; hc <= 0; vc <= 0; end
        else begin
            div <= div + 1;
            if (pix_en) begin
                if (hc == 799) begin hc <= 0; vc <= (vc == 524) ? 10'd0 : vc + 1; end
                else hc <= hc + 1;
            end
        end
    end
    // Four 100 MHz phases per 25 MHz pixel. All coordinates and sync
    // flags refer to the same hc/vc, which advance only at phase 3.
    reg in_edge, in_test, in_ref, in_bar, active, hs_q, vs_q;
    reg [9:0] ehx, evy, ghx, gvy;
    reg [6:0] ix, iy;
    reg [4:0] cx, cy;
    wire [17:0] mx = ehx * 9'd171, my = evy * 9'd171;
    wire [17:0] mgx = ghx * 9'd171, mgy = gvy * 9'd171;
    assign e_addr = {iy, ix};
    assign g_row = cy;
    reg on_box;
    reg [31:0] test_q, rdil_q, ref_q, tdil_q;
    reg have_q, pass_q, is_ref_q;
    always @(posedge clk) begin
        if (rst) begin
            in_edge <= 0; in_test <= 0; in_ref <= 0; in_bar <= 0;
            active <= 0; hs_q <= 1; vs_q <= 1;
            ehx <= 0; evy <= 0; ghx <= 0; gvy <= 0;
            ix <= 0; iy <= 0; cx <= 0; cy <= 0;
            on_box <= 0; test_q <= 0; rdil_q <= 0; ref_q <= 0; tdil_q <= 0;
            have_q <= 0; pass_q <= 0; is_ref_q <= 0;
        end else case (div)
            2'd0: begin
                in_edge <= (hc >= 16) && (hc < 400) && (vc >= 48) && (vc < 432);
                in_test <= (hc >= 432) && (hc < 624) && (vc >= 48) && (vc < 240);
                in_ref  <= (hc >= 432) && (hc < 624) && (vc >= 256) && (vc < 448);
                in_bar  <= (hc >= 16) && (hc < 624) && (vc >= 8) && (vc < 40);
                active <= (hc < 640 && vc < 480);
                hs_q <= ~((hc >= 656) && (hc < 752));
                vs_q <= ~((vc >= 490) && (vc < 492));
                ehx <= hc - 10'd16; evy <= vc - 10'd48;
                ghx <= (hc - 10'd432) >> 1;
                gvy <= ((vc >= 256 && vc < 448 && hc >= 432 && hc < 624) ?
                        (vc - 10'd256) : (vc - 10'd48)) >> 1;
            end
            2'd1: begin
                ix <= mx[15:9]; iy <= my[15:9];
                cx <= mgx[13:9]; cy <= mgy[13:9];
            end
            2'd2: begin
                // Edge RAM also samples e_addr on this edge, so e_data
                // is available for the phase-3 RGB register.
                test_q <= test_row; rdil_q <= rdil_row;
                ref_q <= ref_row; tdil_q <= tdil_row;
                have_q <= have_result; pass_q <= pass; is_ref_q <= is_ref;
                on_box <= have_result &&
                    (((ix == xmin || ix == xmax) && iy >= ymin && iy <= ymax) ||
                     ((iy == ymin || iy == ymax) && ix >= xmin && ix <= xmax));
            end
            default: ;
        endcase
    end
    reg [11:0] c;
    always @* begin
        c = 12'h000;
        if (in_bar)
            c = !have_q ? 12'h444 : is_ref_q ? 12'h22F : pass_q ? 12'h0C0 : 12'hD00;
        else if (in_edge)
            c = on_box ? 12'hFF0 : (e_data ? 12'hFFF : 12'h000);
        else if (in_test)
            c = test_q[cx] ? ((~rdil_q[cx]) ? 12'hF00 : 12'hFFF) : 12'h222;
        else if (in_ref)
            c = ref_q[cx] ? ((~tdil_q[cx] && !is_ref_q) ? 12'hF00 : 12'h0D0) : 12'h222;
    end
    always @(posedge clk) begin
        if (rst) begin hs <= 1; vs <= 1; {r,g,b} <= 12'd0; end
        else if (pix_en) begin
            hs <= hs_q; vs <= vs_q;
            {r, g, b} <= active ? c : 12'h000;
        end
    end
endmodule
