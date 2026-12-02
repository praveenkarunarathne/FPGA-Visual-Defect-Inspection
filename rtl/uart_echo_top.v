// uart_echo_top.v - FIRST LAB TEST (5 minutes). Use with nexys_a7_echo.xdc,
// set this file as Top.  Every byte the PC sends comes back +1 and is shown
// on LED[7:0].  Proves: bitstream loads, COM port + baud rate are right.
// The echo XDC contains only ports used by this top.
module uart_echo_top (
    input  wire        CLK100MHZ,
    input  wire        CPU_RESETN,
    input  wire        UART_TXD_IN,
    output wire        UART_RXD_OUT,
    output reg  [15:0] LED
);
    wire rst = ~CPU_RESETN;
    wire [7:0] d; wire v; wire busy;
    uart_rx #(.CLKS_PER_BIT(868)) rx (.clk(CLK100MHZ), .rst(rst), .rx(UART_TXD_IN), .data(d), .valid(v));
    uart_tx #(.CLKS_PER_BIT(868)) tx (.clk(CLK100MHZ), .rst(rst), .start(v), .data(d + 8'd1),
                                      .tx(UART_RXD_OUT), .busy(busy));
    always @(posedge CLK100MHZ) if (rst) LED <= 0; else if (v) LED <= {LED[15:8] + 8'd1, d};
endmodule
