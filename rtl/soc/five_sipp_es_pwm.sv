// ============================================================================
// five_sipp_es_pwm.sv — General-purpose timer with PWM output and periodic interrupt.
//
// A prescaler divides the system clock; a free-running counter counts up to
// PERIOD then wraps to 0 (one PWM period).  The PWM output is high while the
// counter is below COMPARE (duty = COMPARE/PERIOD).  Every time the counter
// wraps (period rollover) a level interrupt is asserted; it is sticky until
// software clears it by writing 1 to the STATUS.match bit (W1C).
//
// Register map (byte offset within PWM base):
//   0x00 RW : CTRL     bit0 = enable, bit1 = irq_enable
//   0x04 RW : PRESCALE  clock divider (tick every PRESCALE+1 clocks)
//   0x08 RW : PERIOD    counter wrap value (top of ramp)
//   0x0C RW : COMPARE   duty threshold (pwm_out high while cnt < COMPARE)
//   0x10 R  : COUNT     current counter value (RO)
//   0x14 RW1C: STATUS   bit0 = match (period rollover); write 1 to clear
//
// Outputs: pwm_out (duty waveform), irq (level, sticky match & irq_enable).
// ============================================================================

`default_nettype none

module five_sipp_es_pwm (
  input  wire logic        clk, rst,
  input  wire logic [4:0]  addr,          // byte offset within PWM
  input  wire logic [31:0] wdata,
  input  wire logic        we,
  output logic [31:0] rdata,
  output logic        pwm_out,
  output logic        irq
);

  logic        en_r, irqen_r;
  logic [31:0] presc_r, period_r, compare_r;
  logic [31:0] presc_cnt, count_r;
  logic        match_r;              // sticky rollover flag

  logic tick;
  assign tick = en_r && (presc_cnt == 32'h0);

  always_ff @(posedge clk) begin
    if (rst) begin
      en_r      <= 1'b0;
      irqen_r   <= 1'b0;
      presc_r   <= 32'h0;
      period_r  <= 32'hFFFF_FFFF;
      compare_r <= 32'h0;
      presc_cnt <= 32'h0;
      count_r   <= 32'h0;
      match_r   <= 1'b0;
    end else begin
      // ---- register writes ----
      if (we) begin
        case (addr)
          5'h00: begin en_r <= wdata[0]; irqen_r <= wdata[1]; end
          5'h04: presc_r   <= wdata;
          5'h08: period_r  <= wdata;
          5'h0C: compare_r <= wdata;
          5'h14: if (wdata[0]) match_r <= 1'b0;   // W1C clears match
          default: ;
        endcase
      end

      // ---- prescaler + main counter ----
      if (en_r) begin
        if (presc_cnt == 32'h0) begin
          presc_cnt <= presc_r;                   // reload prescale
          if (count_r >= period_r) begin
            count_r <= 32'h0;                      // wrap
            match_r <= 1'b1;                       // period rollover -> sticky
          end else begin
            count_r <= count_r + 32'h1;
          end
        end else begin
          presc_cnt <= presc_cnt - 32'h1;
        end
      end
    end
  end

  // PWM duty: high while below COMPARE.  COMPARE==0 => always low.
  assign pwm_out = en_r && (count_r < compare_r);

  // Level interrupt while match sticky and irq enabled.
  assign irq = match_r && irqen_r;

  // Read mux
  always_comb begin
    case (addr)
      5'h00:   rdata = {30'h0, irqen_r, en_r};
      5'h04:   rdata = presc_r;
      5'h08:   rdata = period_r;
      5'h0C:   rdata = compare_r;
      5'h10:   rdata = count_r;
      5'h14:   rdata = {31'h0, match_r};
      default: rdata = 32'h0;
    endcase
  end

endmodule

`default_nettype wire
