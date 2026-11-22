// ============================================================================
// five_sipp_es_arty_a7.sv — Top wrapper for the Digilent Arty A7-100T
// (Xilinx Artix-7 XC7A100T-1CSG324C — same die as the Nexys A7-100T).
//
// Pin map (see five_sipp_es_arty_a7.xdc, from the Arty A7 master constraints):
//   CLK100      : E3   (100 MHz oscillator)
//   ck_rst      : C2   (reset push-button, ACTIVE-LOW on Arty)
//   led[3:0]    : H5 J5 T9 T10 (4 green user LEDs)
//   uart_txd_in : A9   (host -> FPGA, i.e. our RX)
//   uart_rxd_out: D10  (FPGA -> host, i.e. our TX)
//
// LED meaning:  led[0] = heartbeat (clock alive)
//               led[1] = halted / tohost written
//               led[2] = PASS  (tohost == 1)
//               led[3] = FAIL  (tohost written and != 1)
// UART: 115200-8N1 (five_sipp_es ships a synthesizable UART).
// ============================================================================
`default_nettype none

module five_sipp_es_arty_a7 (
    input  logic       CLK100,
    input  logic       ck_rst,          // active-low reset button
    output logic [3:0] led,
    input  logic       uart_txd_in,     // host -> FPGA (RX)
    output logic       uart_rxd_out     // FPGA -> host (TX)
);
  // 100 MHz -> 50 MHz sys_clk (replace common_pll_stub with an MMCM IP in Vivado)
  logic sys_clk, pll_locked;
  common_pll_stub #(.MUL(1), .DIV(2), .LOCK_CYCLES(16)) u_pll (
      .clk_in(CLK100), .rst_n(ck_rst), .clk_out(sys_clk), .locked(pll_locked));

  // reset: button is active-low; assert async, deassert sync; also hold until PLL lock
  logic sys_rst;
  common_reset_sync #(.DEPTH(3), .ACTIVE_HIGH(1'b1)) u_rst_sync (
      .clk(sys_clk), .async_rst_in(~ck_rst | ~pll_locked), .sync_rst_out(sys_rst));

  logic [7:0]  soc_leds;
  logic [31:0] soc_tohost;
  logic        soc_tohost_we, soc_halted;

  // MEMFILE = a $readmemh image baked into the IRAM at synthesis (Vivado/Libero
  // turn this into BRAM INIT strings). Supply your firmware .mem in the project.
  five_sipp_es_soc #(.CLK_HZ(50_000_000), .UART_BAUD(115_200), .MEMFILE("firmware.mem")) u_soc (
      .clk(sys_clk), .rst(sys_rst), .leds(soc_leds),
      .tohost(soc_tohost), .tohost_we(soc_tohost_we), .halted_o(soc_halted),
      .serial_tx(uart_rxd_out), .serial_rx(uart_txd_in));

  // tohost latch for the result LEDs
  logic        done; logic [31:0] last_tohost;
  always_ff @(posedge sys_clk) begin
    if (sys_rst) begin done <= 1'b0; last_tohost <= 32'h0; end
    else if (soc_tohost_we) begin done <= 1'b1; last_tohost <= soc_tohost; end
  end

  // heartbeat: ~1.5 Hz blink off bit 25 of a free counter @50 MHz
  logic [25:0] hb;
  always_ff @(posedge sys_clk) hb <= hb + 1'b1;

  assign led[0] = hb[25];
  assign led[1] = done;
  assign led[2] = done && (last_tohost == 32'd1);
  assign led[3] = done && (last_tohost != 32'd1);
endmodule

`default_nettype wire
