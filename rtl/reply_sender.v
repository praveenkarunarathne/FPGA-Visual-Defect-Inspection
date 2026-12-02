// reply_sender.v - sends the 20-byte result report to the PC (see README).
module reply_sender #(parameter CLKS_PER_BIT = 868) (
    input  wire         clk,
    input  wire         rst,
    input  wire         send,          // 1-clock pulse
    input  wire [159:0] bytes,         // byte 0 in bits [7:0], byte 19 in [159:152]
    output wire         tx
);
    reg  [159:0] buf_r;
    reg  [4:0]   left;
    reg          go;
    wire         busy;
    uart_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) utx (
        .clk(clk), .rst(rst), .start(go), .data(buf_r[7:0]), .tx(tx), .busy(busy));
    always @(posedge clk) begin
        go <= 1'b0;
        if (rst) begin left <= 0; buf_r <= 0; end
        else if (send) begin buf_r <= bytes; left <= 5'd20; end
        else if (left != 0 && !busy && !go) begin
            go <= 1'b1;
        end else if (go) begin                 // byte handed to uart_tx
            buf_r <= buf_r >> 8; left <= left - 1;
        end
    end
endmodule
