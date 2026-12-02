`timescale 1ns/1ps
module tb_uart_echo;
  localparam C = 868;
  reg clk = 0, reset_n = 0, host_tx = 1;
  wire host_rx;
  wire [15:0] led;
  wire [7:0] received;
  wire valid;
  always #5 clk = !clk;
  uart_echo_top dut (clk, reset_n, host_tx, host_rx, led);
  uart_rx #(.CLKS_PER_BIT(C)) monitor (.clk(clk), .rst(!reset_n), .rx(host_rx), .data(received), .valid(valid));
  task exchange;
    input [7:0] tx;
    integer i;
    begin
      fork
        begin
          @(negedge clk); host_tx = 0;
          repeat (C) @(negedge clk);
          for (i=0; i<8; i=i+1) begin
            host_tx = tx[i];
            repeat (C) @(negedge clk);
          end
          host_tx = 1;
          repeat (C) @(negedge clk);
        end
        begin
          @(posedge valid); #1;
          if (received !== tx + 8'd1 || led[7:0] !== tx) begin
            $display("Echo failed: sent=%h got=%h LED=%h", tx, received, led);
            $finish_and_return(1);
          end
          $display("Echo OK: %h -> %h", tx, received);
        end
      join
      repeat (C) @(negedge clk);
    end
  endtask
  initial begin
    repeat (10) @(negedge clk);
    reset_n = 1;
    exchange(8'h41); exchange(8'h5a); exchange(8'hff);
    if (led[15:8] !== 8'd3) $finish_and_return(1);
    $display("3/3 UART echo checks OK");
    $finish;
  end
  initial begin
    #1000000;
    $display("Timed out waiting for echo");
    $finish_and_return(1);
  end
endmodule
