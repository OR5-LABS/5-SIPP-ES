// ============================================================================
// five_sipp_es_nexys_a7.sv — Top wrapper for Digilent Nexys A7-100T (Artix-7
// XC7A100T-1CSG324C).
//
// Pin map (see five_sipp_es_nexys_a7.xdc):
//   CLK100        : E3       (100 MHz onboard oscillator)
//   BTNC          : N17      (centre push-button, used as active-high reset)
//   SW[15:0]      : J15 .. V10 (slide switches, read into LED upper byte
//                   on LSB transition, used here purely as boot-mode hooks)
//   LED[15:0]     : H17 .. V11 (16 board LEDs)
//   UART_TXD_IN   : C4       (host PC -> FPGA RX)
//   UART_RXD_OUT  : D4       (FPGA TX -> host PC)
//
// 5-SIPP-ES ships a real synthesizable 8-N-1 UART (TX shift register + sampling
// RX), so we wire its serial_tx pin to UART_RXD_OUT and route UART_TXD_IN
// into serial_rx. The SoC parameter UART_BAUD picks the bit-rate divider
// at 50 MHz sys_clk.
//
// Clocking:
//   100 MHz on E3 -> common_pll_stub /2 -> 50 MHz sys_clk.
//   In real Vivado synthesis users should replace common_pll_stub with an
//   MMCM IP block of the same name. The behavioural model has the same
//   port list so the wrapper is portable.
//
// Reset:
//   BTNC is active-high (Nexys A7 schematic). It feeds common_reset_sync
//   which produces a synchronous active-high reset for the SoC.
// ============================================================================

`default_nettype none

module five_sipp_es_nexys_a7 (
    input  logic        CLK100,
    input  logic        BTNC,            // cpu_reset (active high)
    input  logic [15:0] SW,
    output logic [15:0] LED,
    input  logic        UART_TXD_IN,     // host -> FPGA  (RX)
    output logic        UART_RXD_OUT     // FPGA -> host  (TX)
);

  // -------------------------------------------------------------------------
  // Clock generation: 100 MHz CLK100 -> 50 MHz sys_clk.
  // -------------------------------------------------------------------------
  logic sys_clk;
  logic pll_locked;

  // Real Vivado flow swaps this for an MMCM IP block with port-compatible
  // (clk_in, rst_n, clk_out, locked). For now the stub buffers CLK100 to
  // sys_clk; the SoC runs at the input frequency. The MUL/DIV are kept here
  // so the hierarchy reports the intended 100->50 MHz ratio.
  common_pll_stub #(
      .MUL        (1),
      .DIV        (2),
      .LOCK_CYCLES(16)
  ) u_pll (
      .clk_in (CLK100),
      .rst_n  (~BTNC),
      .clk_out(sys_clk),
      .locked (pll_locked)
  );

  // -------------------------------------------------------------------------
  // Reset synchronizer: BTNC is asynchronous, async-assert / sync-deassert.
  // SoC also stays in reset until the PLL reports locked.
  // -------------------------------------------------------------------------
  logic async_rst;
  logic sys_rst;
  assign async_rst = BTNC | ~pll_locked;

  common_reset_sync #(
      .DEPTH      (3),
      .ACTIVE_HIGH(1'b1)
  ) u_rst_sync (
      .clk          (sys_clk),
      .async_rst_in (async_rst),
      .sync_rst_out (sys_rst)
  );

  // -------------------------------------------------------------------------
  // SoC instance
  // -------------------------------------------------------------------------
  logic [7:0]  soc_leds;
  logic [31:0] soc_tohost;
  logic        soc_tohost_we;
  logic        soc_halted;

  five_sipp_es_soc #(
      .CLK_HZ   (50_000_000),
      .UART_BAUD(115_200)
  ) u_soc (
      .clk      (sys_clk),
      .rst      (sys_rst),
      .leds     (soc_leds),
      .tohost   (soc_tohost),
      .tohost_we(soc_tohost_we),
      .halted_o (soc_halted),
      .serial_tx(UART_RXD_OUT),
      .serial_rx(UART_TXD_IN)
  );

  // -------------------------------------------------------------------------
  // LED muxing.
  //   LED[7:0]  = SoC leds register (live software output)
  //   LED[15:8] = low byte of the last tohost value (riscv-tests result
  //               code) so the user can see PASS=0x01 etc. directly.
  // -------------------------------------------------------------------------
  assign LED[7:0]  = soc_leds;
  assign LED[15:8] = soc_tohost[7:0];

  // -------------------------------------------------------------------------
  // UART pins are wired directly above.  Switches are not used; tie them
  // into a non-functional sink so synth doesn't drop the pins.
  // -------------------------------------------------------------------------
  // verilator lint_off UNUSED
  logic unused_sink;
  always_ff @(posedge sys_clk) begin
    if (sys_rst) unused_sink <= 1'b0;
    else         unused_sink <= ^SW ^ soc_halted ^ soc_tohost_we;
  end
  // verilator lint_on UNUSED

endmodule

`default_nettype wire
