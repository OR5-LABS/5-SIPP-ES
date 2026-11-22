// ============================================================================
// five_sipp_es_ecp5_evn.sv — Top wrapper for the Lattice ECP5-5G Evaluation Board
// (LFE5UM5G-85F-8BG381C).
//
// Pin map (see five_sipp_es_ecp5_evn.lpf):
//   CLK12        : pin A10  (12 MHz onboard oscillator)
//   BTN_RESET    : pin G2   (push-button reset, active low)
//   LED0..LED7   : pins A13..G14 (red user LEDs on the ECP5 EVN silk)
//   UART_RX      : pin P2   (FTDI bridge -> FPGA)
//   UART_TX      : pin P3   (FPGA -> FTDI bridge)
//
// Clocking:
//   We feed the 12 MHz osc straight into common_pll_stub (configured as
//   MUL=4 DIV=1 -> documents a 48 MHz target for the real ECPPLL drop-in).
//   The behavioural model just buffers the input, so simulation runs at
//   12 MHz; a real bitstream should replace common_pll_stub with an EHXPLLL
//   primitive (port-compatible) for ~48 MHz operation.
// ============================================================================

`default_nettype none

module five_sipp_es_ecp5_evn (
    input  logic       CLK12,
    input  logic       BTN_RESET,    // active low
    output logic [7:0] LED,
    input  logic       UART_RX,
    output logic       UART_TX
);

  // -------------------------------------------------------------------------
  // PLL (behavioural stub; replaceable with EHXPLLL on real silicon).
  // -------------------------------------------------------------------------
  logic sys_clk;
  logic pll_locked;

  common_pll_stub #(
      .MUL        (4),
      .DIV        (1),
      .LOCK_CYCLES(32)
  ) u_pll (
      .clk_in (CLK12),
      .rst_n  (BTN_RESET),
      .clk_out(sys_clk),
      .locked (pll_locked)
  );

  // -------------------------------------------------------------------------
  // Reset.
  // -------------------------------------------------------------------------
  logic async_rst;
  logic sys_rst;
  assign async_rst = ~BTN_RESET | ~pll_locked;

  common_reset_sync #(
      .DEPTH      (3),
      .ACTIVE_HIGH(1'b1)
  ) u_rst_sync (
      .clk          (sys_clk),
      .async_rst_in (async_rst),
      .sync_rst_out (sys_rst)
  );

  // -------------------------------------------------------------------------
  // SoC
  // -------------------------------------------------------------------------
  logic [7:0]  soc_leds;
  logic [31:0] soc_tohost;
  logic        soc_tohost_we;
  logic        soc_halted;

  five_sipp_es_soc #(
      .CLK_HZ   (48_000_000),
      .UART_BAUD(115_200)
  ) u_soc (
      .clk      (sys_clk),
      .rst      (sys_rst),
      .leds     (soc_leds),
      .tohost   (soc_tohost),
      .tohost_we(soc_tohost_we),
      .halted_o (soc_halted),
      .serial_tx(UART_TX),
      .serial_rx(UART_RX)
  );

  // -------------------------------------------------------------------------
  // 8 LEDs straight from the SoC leds register.
  // -------------------------------------------------------------------------
  assign LED = soc_leds;

  // -------------------------------------------------------------------------
  // UART pins wired into five_sipp_es_soc above.
  // -------------------------------------------------------------------------
  // verilator lint_off UNUSED
  logic unused_sink;
  always_ff @(posedge sys_clk) begin
    if (sys_rst) unused_sink <= 1'b0;
    else         unused_sink <= soc_halted ^ soc_tohost_we ^ ^soc_tohost;
  end
  // verilator lint_on UNUSED

endmodule

`default_nettype wire
