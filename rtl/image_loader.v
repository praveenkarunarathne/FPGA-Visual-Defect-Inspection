// image_loader.v - receives a picture from the PC and writes it into gray RAM.
// Packet from PC:  0xA5 0x5A <type> <16384 pixel bytes, row by row>
//   type 'T' (0x54) = test image,  'R' (0x52) = new reference image
// While receiving it also adds all pixels -> mean brightness (sum / 16384).
module image_loader #(parameter TIMEOUT = 20_000_000) (   // 0.2 s at 100 MHz
    input  wire        clk,
    input  wire        rst,
    input  wire [7:0]  rx_data,
    input  wire        rx_valid,
    output reg         we,
    output reg  [13:0] waddr,
    output reg  [7:0]  wdata,
    output reg         frame_done,    // 1-clock pulse: full image received
    output reg         is_ref,        // type of the last frame
    output reg  [7:0]  mean,
    output wire        loading
);
    localparam H1 = 2'd0, H2 = 2'd1, TYP = 2'd2, DAT = 2'd3;
    reg [1:0]  state;
    reg [14:0] cnt;
    reg [21:0] sum;
    reg [24:0] idle;
    assign loading = (state == DAT);

    always @(posedge clk) begin
        we <= 1'b0; frame_done <= 1'b0;
        if (rst) begin
            state <= H1; cnt <= 0; sum <= 0; idle <= 0; is_ref <= 0; mean <= 0;
        end else begin
            if (rx_valid) idle <= 0;
            else if (state != H1) begin
                idle <= idle + 1;
                if (idle == TIMEOUT) state <= H1;     // PC stopped mid-frame -> start over
            end
            if (rx_valid) case (state)
                H1:  if (rx_data == 8'hA5) state <= H2;
                H2:  state <= (rx_data == 8'h5A) ? TYP : (rx_data == 8'hA5 ? H2 : H1);
                TYP: begin
                         if (rx_data == 8'h54 || rx_data == 8'h52) begin
                             is_ref <= (rx_data == 8'h52);
                             state <= DAT; cnt <= 0; sum <= 0;
                         end else state <= H1;
                     end
                DAT: begin
                         we <= 1'b1; waddr <= cnt[13:0]; wdata <= rx_data;
                         sum <= sum + rx_data;
                         if (cnt == 15'd16383) begin
                             state <= H1; frame_done <= 1'b1;
                             mean <= (sum + rx_data) >> 14;
                         end
                         cnt <= cnt + 1;
                     end
            endcase
        end
    end
endmodule
