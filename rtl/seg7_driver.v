// seg7_driver.v - shows 8 characters on the 8-digit display (one digit at a time,
// switched fast enough (~95 Hz) that the eye sees all eight).
// seg pattern bits = {g,f,e,d,c,b,a}, 1 = segment on.  Board pins are active-low.
module seg7_driver (
    input  wire        clk,
    input  wire [55:0] chars,          // digit 7 in [55:49] ... digit 0 in [6:0]
    output reg  [6:0]  seg_n,          // {CG,CF,CE,CD,CC,CB,CA}
    output reg  [7:0]  an_n
);
    reg [19:0] cnt;
    wire [2:0] d = cnt[19:17];
    always @(posedge clk) begin
        cnt   <= cnt + 1;
        an_n  <= ~(8'd1 << d);
        seg_n <= ~(chars >> (d * 7));
    end
    initial cnt = 0;
endmodule
