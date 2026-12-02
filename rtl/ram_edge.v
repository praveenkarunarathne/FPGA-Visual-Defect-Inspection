// ram_edge.v - 16384 x 1 bit Sobel edge map.
// Port A: read/write by the inspector.  Port B: read-only for the VGA view.
module ram_edge (
    input  wire        clk,
    input  wire        a_we,
    input  wire [13:0] a_addr,
    input  wire        a_wdata,
    output reg         a_rdata,
    input  wire [13:0] b_addr,
    output reg         b_rdata
);
    reg mem [0:16383];
    integer i;
    initial for (i = 0; i < 16384; i = i + 1) mem[i] = 1'b0;
    always @(posedge clk) begin
        if (a_we) mem[a_addr] <= a_wdata;
        a_rdata <= mem[a_addr];
    end
    always @(posedge clk) b_rdata <= mem[b_addr];
endmodule
