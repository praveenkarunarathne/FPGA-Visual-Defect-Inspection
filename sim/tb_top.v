// tb_top.v - end-to-end testbench: sends an image over the (simulated) UART
// exactly like the PC does, waits for the FPGA's 20-byte report and compares it
// with the answer from the Python golden model.
//
// Plusargs (all optional):
//   +REF=images/box_large.mem  send this first as a reference ('R') image
//   +EXPREF=expected/x.exp     expected report for the reference
//   +IMG=images/box_small.mem  test image ('T')
//   +EXP=expected/box_small.exp
//   +SW=0                      value of SW[15:0]
// Vivado xsim: set these in Simulation Settings -> xsim.simulate.xsim.more_options
//   e.g.  -testplusarg IMG=../../../../sim/images/box_small.mem
`timescale 1ns/1ps
module tb_top;
    localparam CPB = 16;                     // fast UART for simulation only
    reg clk = 0; always #5 clk = ~clk;       // 100 MHz
    reg resetn = 0;
    reg rx = 1;                              // PC -> FPGA line
    wire tx;                                 // FPGA -> PC line
    reg [15:0] sw = 0;
    wire [15:0] led;

    nexys_top #(.CLKS_PER_BIT(CPB), .TIMEOUT(2_000_000), .DEBOUNCE(10)) dut (
        .CLK100MHZ(clk), .CPU_RESETN(resetn), .UART_TXD_IN(rx), .UART_RXD_OUT(tx),
        .SW(sw), .BTNC(1'b0), .BTNU(1'b0), .LED(led),
        .LED16_R(), .LED16_G(), .LED16_B(), .CA(), .CB(), .CC(), .CD(), .CE(), .CF(), .CG(), .DP(),
        .AN(), .VGA_R(), .VGA_G(), .VGA_B(), .VGA_HS(), .VGA_VS());

    reg [7:0] img [0:16383];
    reg [7:0] exp_b [0:19];
    reg [7:0] got [0:19];
    reg [1023:0] fimg, fexp, fref, fexpref;
    integer errors = 0, n, swv;

    task send_byte(input [7:0] v);
        integer bi;
        begin
            rx = 0; repeat (CPB) @(posedge clk);                 // start bit
            for (bi = 0; bi < 8; bi = bi + 1) begin rx = v[bi]; repeat (CPB) @(posedge clk); end
            rx = 1; repeat (CPB) @(posedge clk);                 // stop bit
        end
    endtask

    task recv_byte(output [7:0] v);
        integer bi;
        begin
            @(negedge tx);                                       // start bit begins
            repeat (CPB + CPB/2) @(posedge clk);                 // middle of bit 0
            for (bi = 0; bi < 8; bi = bi + 1) begin v[bi] = tx; repeat (CPB) @(posedge clk); end
        end
    endtask

    task send_image(input [7:0] typ);
        integer p;
        begin
            send_byte(8'hA5); send_byte(8'h5A); send_byte(typ);
            for (p = 0; p < 16384; p = p + 1) send_byte(img[p]);
        end
    endtask

    task get_and_check(input [1023:0] expfile);
        integer q; reg [7:0] chk;
        begin
            for (q = 0; q < 20; q = q + 1) recv_byte(got[q]);
            chk = 0;
            for (q = 1; q < 19; q = q + 1) chk = chk ^ got[q];
            $write("  FPGA reply :");
            for (q = 0; q < 20; q = q + 1) $write(" %02x", got[q]);
            $display("");
            $display("  decision   : %s  reason=%0d  bbox x=%0d..%0d y=%0d..%0d  missing=%0d extra=%0d",
                     got[1][0] ? "PASS" : "DEFECT", got[18], got[5], got[6], got[7], got[8],
                     {got[9], got[10]}, {got[11], got[12]});
            if (chk !== got[19]) begin $display("  ERROR: checksum"); errors = errors + 1; end
            if (expfile != 0) begin
                $readmemh(expfile, exp_b);
                for (q = 0; q < 20; q = q + 1)
                    if (q != 17 && q != 19 && got[q] !== exp_b[q]) begin
                        $display("  MISMATCH byte %0d: FPGA=%02x model=%02x", q, got[q], exp_b[q]);
                        errors = errors + 1;
                    end
            end
        end
    endtask

    initial begin
        if (!$value$plusargs("IMG=%s", fimg))   fimg = "images/box_small.mem";
        if (!$value$plusargs("EXP=%s", fexp))   fexp = 0;
        if (!$value$plusargs("REF=%s", fref))   fref = 0;
        if (!$value$plusargs("EXPREF=%s", fexpref)) fexpref = 0;
        if ($value$plusargs("SW=%d", swv)) sw = swv;
        repeat (20) @(posedge clk); resetn = 1;
        repeat (200) @(posedge clk);                             // ideal reference loads (~40 clocks)
        if (fref != 0) begin
            $readmemh(fref, img);
            $display("Sending REFERENCE %0s", fref);
            fork send_image(8'h52); get_and_check(fexpref); join
        end
        $readmemh(fimg, img);
        $display("Sending TEST %0s  (SW=%0d)", fimg, sw);
        fork send_image(8'h54); get_and_check(fexp); join
        if (errors == 0) $display("RESULT: OK (matches golden model)");
        else             $display("RESULT: FAIL (%0d errors)", errors);
        $finish;
    end
    initial begin #200_000_000; $display("RESULT: FAIL (timeout)"); $finish; end
endmodule
