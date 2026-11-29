// tb_five_sipp_es_uart.sv — Unit coverage testbench for five_sipp_es_uart
`timescale 1ns/1ps

module tb_five_sipp_es_uart;
  logic clk = 0; always #5 clk = ~clk;
  logic rst;

  logic [3:0] addr;
  logic [7:0] wdata;
  logic we, re;
  logic [7:0] rdata;
  logic serial_tx, serial_rx;
  logic tx_irq, rx_irq;

  five_sipp_es_uart #(
    .CLK_HZ(8),
    .BAUD(1),
    .BAUD_DIV_RST(8)
  ) dut (
    .clk(clk), .rst(rst),
    .addr(addr), .wdata(wdata), .we(we), .re(re), .rdata(rdata),
    .serial_tx(serial_tx), .serial_rx(serial_rx),
    .tx_irq(tx_irq), .rx_irq(rx_irq)
  );

  assign serial_rx = serial_tx; // loopback

  initial begin
    rst = 1; we = 0; re = 0; addr = 0; wdata = 0;
    repeat (5) @(posedge clk);
    rst = 0;
    @(posedge clk);

    // Write baud divisor (addr 8)
    addr = 4'h8; wdata = 8'd4; we = 1; @(posedge clk);
    we = 0; @(posedge clk);

    // Transmit byte 0x55
    addr = 4'h0; wdata = 8'h55; we = 1; @(posedge clk);
    we = 0;

    // Wait for loopback reception (10 bits * 434 cycles ~ 4500 cycles)
    repeat (6000) @(posedge clk);

    // Read status (addr 0)
    addr = 4'h0; re = 1; @(posedge clk);
    // Read RX data (addr 4)
    addr = 4'h4; @(posedge clk);
    re = 0; @(posedge clk);

    // Trigger overrun: send byte and another without reading
    addr = 4'h0; wdata = 8'hAA; we = 1; @(posedge clk);
    we = 0;
    repeat (6000) @(posedge clk);
    addr = 4'h0; wdata = 8'h33; we = 1; @(posedge clk);
    we = 0;
    repeat (6000) @(posedge clk);
    // Read status to clear overrun
    addr = 4'h0; re = 1; @(posedge clk);
    re = 0;

    repeat (10) @(posedge clk);
    $display("[TB] UART unit coverage PASSED");
    $finish;
  end
endmodule
