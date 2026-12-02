// =============================================================================
// nexys_top.v - top level for the Digilent Nexys A7-100T (xc7a100tcsg324-1)
// FPGA-Based Visual Defect Inspection Using Sobel Edge Detection and
// Reference-Image Comparison
//
// PC --USB-UART 115200--> image_loader -> gray RAM -> box_inspector -> results
// results -> LEDs, 7-segment, VGA, and a 20-byte report back to the PC.
//
// SW[1:0] Sobel threshold (0 = mean, 1 = mean/2, 2 = 1.5*mean, 3 = mean/4)
// SW[2]   square mode (also require width ~= height)
// BTNC    inspect the last image again (e.g. after changing switches)
// BTNU    restore the built-in ideal box reference
// CPU_RESETN (red button) = reset
// =============================================================================
module nexys_top #(
    parameter CLKS_PER_BIT = 868,          // 100 MHz / 115200 baud
    parameter TIMEOUT      = 20_000_000,
    parameter DEBOUNCE     = 1_000_000     // 10 ms
)(
    input  wire        CLK100MHZ,
    input  wire        CPU_RESETN,
    input  wire        UART_TXD_IN,        // PC -> FPGA
    output wire        UART_RXD_OUT,       // FPGA -> PC
    input  wire [15:0] SW,
    input  wire        BTNC, BTNU,
    output wire [15:0] LED,
    output wire        LED16_R, LED16_G, LED16_B,
    output wire        CA, CB, CC, CD, CE, CF, CG, DP,
    output wire [7:0]  AN,
    output wire [3:0]  VGA_R, VGA_G, VGA_B,
    output wire        VGA_HS, VGA_VS
);
    wire clk = CLK100MHZ;
    // ---- reset synchronizer ----
    reg [2:0] rst_sr = 3'b111;
    always @(posedge clk) rst_sr <= {rst_sr[1:0], ~CPU_RESETN};
    wire rst = rst_sr[2];

    // ---- buttons: synchronize + debounce + rising-edge pulse ----
    reg [1:0] bc_s, bu_s; reg bc_d, bu_d, bc_q, bu_q; reg [20:0] bc_c, bu_c;
    always @(posedge clk) begin
        bc_s <= {bc_s[0], BTNC}; bu_s <= {bu_s[0], BTNU};
        if (bc_s[1] != bc_d) begin bc_c <= bc_c + 1; if (bc_c == DEBOUNCE) begin bc_d <= bc_s[1]; bc_c <= 0; end end else bc_c <= 0;
        if (bu_s[1] != bu_d) begin bu_c <= bu_c + 1; if (bu_c == DEBOUNCE) begin bu_d <= bu_s[1]; bu_c <= 0; end end else bu_c <= 0;
        bc_q <= bc_d; bu_q <= bu_d;
    end
    initial begin bc_d = 0; bu_d = 0; bc_q = 0; bu_q = 0; bc_c = 0; bu_c = 0; bc_s = 0; bu_s = 0; end
    wire btnc_p = bc_d & ~bc_q;
    wire btnu_p = bu_d & ~bu_q;

    // ---- UART receive + image loader ----
    wire [7:0] rx_data; wire rx_valid;
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) urx (
        .clk(clk), .rst(rst), .rx(UART_TXD_IN), .data(rx_data), .valid(rx_valid));
    wire ld_we, frame_done, frame_is_ref, loading; wire [13:0] ld_addr; wire [7:0] ld_data, mean;
    image_loader #(.TIMEOUT(TIMEOUT)) ldr (
        .clk(clk), .rst(rst), .rx_data(rx_data), .rx_valid(rx_valid),
        .we(ld_we), .waddr(ld_addr), .wdata(ld_data), .frame_done(frame_done),
        .is_ref(frame_is_ref), .mean(mean), .loading(loading));

    // ---- memories ----
    wire [13:0] g_addr, e_addr, v_eaddr; wire [7:0] g_data; wire e_we, e_wdata, e_rdata, v_edata;
    ram_gray gram (.clk(clk), .we(ld_we), .waddr(ld_addr), .wdata(ld_data), .raddr(g_addr), .rdata(g_data));
    ram_edge eram (.clk(clk), .a_we(e_we), .a_addr(e_addr), .a_wdata(e_wdata), .a_rdata(e_rdata),
                   .b_addr(v_eaddr), .b_rdata(v_edata));

    // ---- inspector ----
    wire start = frame_done | btnc_p;
    wire is_ref_start = frame_done & frame_is_ref;
    wire busy, done;
    wire [7:0] r_mean; wire [9:0] r_thr; wire [6:0] r_xmin, r_xmax, r_ymin, r_ymax;
    wire [10:0] r_missing, r_extra, r_cells; wire [14:0] r_edges; wire [2:0] r_reason;
    wire r_pass, r_found, r_size_ok, r_miss_ok, r_extra_ok, r_aspect_ok, r_square_mode, r_is_ref;
    wire [4:0] v_row; wire [31:0] v_test, v_rdil, v_ref, v_tdil;
    box_inspector insp (
        .clk(clk), .rst(rst), .start(start), .is_ref_in(is_ref_start), .load_ideal(btnu_p),
        .thr_mode(SW[1:0]), .square_mode(SW[2]), .mean_in(mean),
        .g_addr(g_addr), .g_data(g_data),
        .e_addr(e_addr), .e_we(e_we), .e_wdata(e_wdata), .e_rdata(e_rdata),
        .busy(busy), .done(done),
        .r_mean(r_mean), .r_thr(r_thr), .r_xmin(r_xmin), .r_xmax(r_xmax), .r_ymin(r_ymin), .r_ymax(r_ymax),
        .r_missing(r_missing), .r_extra(r_extra), .r_cells(r_cells), .r_edges(r_edges),
        .r_pass(r_pass), .r_found(r_found), .r_size_ok(r_size_ok), .r_miss_ok(r_miss_ok),
        .r_extra_ok(r_extra_ok), .r_aspect_ok(r_aspect_ok), .r_square_mode(r_square_mode),
        .r_is_ref(r_is_ref), .r_reason(r_reason),
        .v_row(v_row), .v_test(v_test), .v_rdil(v_rdil), .v_ref(v_ref), .v_tdil(v_tdil));

    // ---- image counter (binary for UART, BCD for the display) ----
    reg [7:0] count; reg [15:0] bcd; reg have_result; reg send;
    always @(posedge clk) begin
        send <= 1'b0;
        if (rst) begin count <= 0; bcd <= 0; have_result <= 0; end
        else if (done) begin
            count <= count + 1; have_result <= 1'b1; send <= 1'b1;
            if (bcd[3:0] != 9) bcd[3:0] <= bcd[3:0] + 1;
            else begin
                bcd[3:0] <= 0;
                if (bcd[7:4] != 9) bcd[7:4] <= bcd[7:4] + 1;
                else begin
                    bcd[7:4] <= 0;
                    if (bcd[11:8] != 9) bcd[11:8] <= bcd[11:8] + 1;
                    else begin bcd[11:8] <= 0; bcd[15:12] <= (bcd[15:12] == 9) ? 4'd0 : bcd[15:12] + 1; end
                end
            end
        end
    end

    // ---- 20-byte report to the PC ----
    wire [7:0] status = {r_is_ref, r_square_mode, r_aspect_ok, r_extra_ok, r_miss_ok, r_size_ok, r_found, r_pass};
    wire [7:0] b [0:19];
    assign b[0]  = 8'hB5;              assign b[1]  = status;
    assign b[2]  = r_mean;             assign b[3]  = {6'd0, r_thr[9:8]};
    assign b[4]  = r_thr[7:0];         assign b[5]  = {1'b0, r_xmin};
    assign b[6]  = {1'b0, r_xmax};     assign b[7]  = {1'b0, r_ymin};
    assign b[8]  = {1'b0, r_ymax};     assign b[9]  = {5'd0, r_missing[10:8]};
    assign b[10] = r_missing[7:0];     assign b[11] = {5'd0, r_extra[10:8]};
    assign b[12] = r_extra[7:0];       assign b[13] = {5'd0, r_cells[10:8]};
    assign b[14] = r_cells[7:0];       assign b[15] = {1'b0, r_edges[14:8]};
    assign b[16] = r_edges[7:0];       assign b[17] = count;
    assign b[18] = {5'd0, r_reason};
    assign b[19] = b[1]^b[2]^b[3]^b[4]^b[5]^b[6]^b[7]^b[8]^b[9]^b[10]^b[11]^b[12]^b[13]^b[14]^b[15]^b[16]^b[17]^b[18];
    wire [159:0] packet = {b[19],b[18],b[17],b[16],b[15],b[14],b[13],b[12],b[11],b[10],
                           b[9],b[8],b[7],b[6],b[5],b[4],b[3],b[2],b[1],b[0]};
    reply_sender #(.CLKS_PER_BIT(CLKS_PER_BIT)) rs (
        .clk(clk), .rst(rst), .send(send), .bytes(packet), .tx(UART_RXD_OUT));

    // ---- 7-segment text ----  {g,f,e,d,c,b,a}
    localparam [6:0] C_BL = 7'b0000000, C_DASH = 7'b1000000, C_P = 7'b1110011,
                     C_A = 7'b1110111, C_S = 7'b1101101, C_D = 7'b1011110,
                     C_E = 7'b1111001, C_F = 7'b1110001, C_R = 7'b1010000,
                     C_L = 7'b0111000, C_O = 7'b1011100;
    function [6:0] hex7; input [3:0] v;
        case (v)
            4'd0: hex7 = 7'b0111111; 4'd1: hex7 = 7'b0000110; 4'd2: hex7 = 7'b1011011;
            4'd3: hex7 = 7'b1001111; 4'd4: hex7 = 7'b1100110; 4'd5: hex7 = 7'b1101101;
            4'd6: hex7 = 7'b1111101; 4'd7: hex7 = 7'b0000111; 4'd8: hex7 = 7'b1111111;
            4'd9: hex7 = 7'b1101111; default: hex7 = 7'b1000000;
        endcase
    endfunction
    reg [27:0] word;
    always @* begin
        if (loading)                         word = {C_L, C_O, C_A, C_D};          // LOAd
        else if (!have_result)               word = {C_DASH, C_DASH, C_DASH, C_DASH};
        else if (r_is_ref && r_pass)         word = {C_R, C_E, C_F, C_BL};         // rEF  (reference stored)
        else if (r_pass)                     word = {C_P, C_A, C_S, C_S};          // PASS
        else                                 word = {C_D, C_E, C_F, hex7({1'b0, r_reason})}; // dEF3 ...
    end
    wire [55:0] chars = {word, hex7(bcd[15:12]), hex7(bcd[11:8]), hex7(bcd[7:4]), hex7(bcd[3:0])};
    wire [6:0] seg_n;
    seg7_driver s7 (.clk(clk), .chars(chars), .seg_n(seg_n), .an_n(AN));
    assign {CG, CF, CE, CD, CC, CB, CA} = seg_n;
    assign DP = 1'b1;

    // ---- LEDs ----
    assign LED[0]  = r_pass;      assign LED[1] = r_found;    assign LED[2] = r_size_ok;
    assign LED[3]  = r_miss_ok;   assign LED[4] = r_extra_ok; assign LED[5] = r_aspect_ok;
    assign LED[6]  = SW[2];       assign LED[7] = r_is_ref;
    assign LED[10:8] = r_reason;  assign LED[13:11] = 3'd0;
    assign LED[14] = loading;     assign LED[15] = busy;
    reg [3:0] pwm; always @(posedge clk) pwm <= pwm + 1; initial pwm = 0;
    wire dim = (pwm == 0);                                    // RGB LED at 1/16 brightness
    assign LED16_G = dim & have_result & r_pass & ~r_is_ref;
    assign LED16_R = dim & have_result & ~r_pass;
    assign LED16_B = dim & (loading | (have_result & r_is_ref & r_pass));

    // ---- VGA ----
    vga_view vga (
        .clk(clk), .rst(rst), .e_addr(v_eaddr), .e_data(v_edata), .g_row(v_row),
        .test_row(v_test), .rdil_row(v_rdil), .ref_row(v_ref), .tdil_row(v_tdil),
        .xmin(r_xmin), .xmax(r_xmax), .ymin(r_ymin), .ymax(r_ymax),
        .have_result(have_result), .pass(r_pass), .is_ref(r_is_ref),
        .r(VGA_R), .g(VGA_G), .b(VGA_B), .hs(VGA_HS), .vs(VGA_VS));
endmodule
