// ============================================================================
// five_sipp_es_icebreaker.sv — Top wrapper for the 1bitsquared iCEBreaker
// (Lattice iCE40-UP5K-SG48).
//
// Pin map (see five_sipp_es_icebreaker.pcf):
//   CLK12        : pin 35   (12 MHz onboard oscillator)
//   UART_RX      : pin 9    (FTDI bridge -> FPGA)
//   UART_TX      : pin 6    (FPGA -> FTDI bridge)
//   LED1..LED5   : pins 11/37/41/35/40 (onboard LEDs)
//   LED_R/G/B    : pins 27/26/25       (onboard RGB)
//
// Clocking:
//   The SoC runs straight from the 12 MHz oscillator. UP5K can comfortably
//   handle 5-SIPP-ES (RV32IMAC) at 12 MHz post-PnR. If you want to push to
//   24/48 MHz, drop in an SB_PLL40_CORE — the pin list stays the same.
//
// Reset:
//   No dedicated reset button on the iCEBreaker, so we generate a power-on
//   reset from a counter that releases after 256 clk_in cycles.
// ============================================================================

`default_nettype none

module five_sipp_es_icebreaker (
    input  logic CLK12,
    input  logic UART_RX,
    output logic UART_TX,
    output logic LED1,
    output logic LED2,
    output logic LED3,
    output logic LED4,
    output logic LED5,
    output logic LED_R,
    output logic LED_G,
    output logic LED_B
);

  // -------------------------------------------------------------------------
  // Power-on reset.
  // -------------------------------------------------------------------------
  logic [7:0] por_cnt;
  logic       por_rst;
  initial begin
    por_cnt = 8'h0;
    por_rst = 1'b1;
  end
  always_ff @(posedge CLK12) begin
    if (por_cnt != 8'hFF) por_cnt <= por_cnt + 8'h1;
    else                  por_rst <= 1'b0;
  end

  // Reset synchronizer (async-assert, sync-deassert).
  logic sys_rst;
  common_reset_sync #(
      .DEPTH      (3),
      .ACTIVE_HIGH(1'b1)
  ) u_rst_sync (
      .clk          (CLK12),
      .async_rst_in (por_rst),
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
      .CLK_HZ    (12_000_000),
      .UART_BAUD (115_200),
      .IRAM_WORDS(4096),     // 16 KB IRAM - UP5K BRAM is tight
      .DRAM_WORDS(4096)      // 16 KB DRAM
  ) u_soc (
      .clk      (CLK12),
      .rst      (sys_rst),
      .leds     (soc_leds),
      .tohost   (soc_tohost),
      .tohost_we(soc_tohost_we),
      .halted_o (soc_halted),
      .serial_tx(UART_TX),
      .serial_rx(UART_RX)
  );

  // -------------------------------------------------------------------------
  // LEDs
  //   The 5 single-colour LEDs show the low 5 bits of the soc leds register.
  //   The RGB LED encodes status:
  //     LED_R = halted
  //     LED_G = tohost == 1 (PASS)
  //     LED_B = tohost_we   (tohost write pulse)
  // -------------------------------------------------------------------------
  assign LED1 = soc_leds[0];
  assign LED2 = soc_leds[1];
  assign LED3 = soc_leds[2];
  assign LED4 = soc_leds[3];
  assign LED5 = soc_leds[4];
  assign LED_R = soc_halted;
  assign LED_G = (soc_tohost == 32'h1);
  assign LED_B = soc_tohost_we;

  // -------------------------------------------------------------------------
  // UART pins wired directly into five_sipp_es_soc above.  Tie unused soc bits
  // through a non-functional sink so synth keeps them visible.
  // -------------------------------------------------------------------------
  // verilator lint_off UNUSED
  logic unused_sink;
  always_ff @(posedge CLK12) begin
    if (sys_rst) unused_sink <= 1'b0;
    else         unused_sink <= soc_leds[7] ^ soc_leds[6] ^ soc_leds[5];
  end
  // verilator lint_on UNUSED

endmodule

`default_nettype wire
