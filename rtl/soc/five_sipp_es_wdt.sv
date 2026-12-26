// ============================================================================
// five_sipp_es_wdt.sv — Watchdog Timer
//
// A down-counter reloaded from RELOAD on every "kick".  While enabled the
// counter decrements each clock; if it reaches 0 without being kicked the
// watchdog fires: it asserts a level interrupt (irq) and pulses a reset
// request (rst_req) for one cycle.  A kick reloads the counter and, if the
// timeout had already fired, clears the sticky fired flag.
//
// Register map (byte offset within WDT base):
//   0x00 RW : CTRL    bit0 = enable, bit1 = irq_enable, bit2 = reset_enable
//   0x04 RW : RELOAD  value loaded into the down-counter on kick / enable
//   0x08 W  : KICK    write the magic value 0x600D_600D to reload (pet the dog)
//   0x0C R  : COUNT   current down-counter value (RO)
//   0x10 RW1C: STATUS bit0 = fired (timed out); write 1 to clear
//
// Outputs: irq (level, fired & irq_enable), rst_req (1-cycle pulse on timeout
// when reset_enable).  A test that never kicks sees fired=1; a test that kicks
// often enough keeps fired=0 (negative control).
// ============================================================================

`default_nettype none

module five_sipp_es_wdt (
  input  wire logic        clk, rst,
  input  wire logic [4:0]  addr,
  input  wire logic [31:0] wdata,
  input  wire logic        we,
  output logic [31:0] rdata,
  output logic        irq,
  output logic        rst_req
);

  localparam logic [31:0] KICK_MAGIC = 32'h600D_600D;

  logic        en_r, irqen_r, rsten_r;
  logic [31:0] reload_r, count_r;
  logic        fired_r;

  logic kick;
  assign kick = we && (addr == 5'h08) && (wdata == KICK_MAGIC);

  always_ff @(posedge clk) begin
    if (rst) begin
      en_r     <= 1'b0;
      irqen_r  <= 1'b0;
      rsten_r  <= 1'b0;
      reload_r <= 32'hFFFF_FFFF;
      count_r  <= 32'hFFFF_FFFF;
      fired_r  <= 1'b0;
      rst_req  <= 1'b0;
    end else begin
      rst_req <= 1'b0;                       // default: no reset pulse

      // ---- register writes ----
      if (we) begin
        case (addr)
          5'h00: begin
            en_r    <= wdata[0];
            irqen_r <= wdata[1];
            rsten_r <= wdata[2];
            // enabling (re)loads the counter
            if (wdata[0] && !en_r) count_r <= reload_r;
          end
          5'h04: reload_r <= wdata;
          5'h10: if (wdata[0]) fired_r <= 1'b0;   // W1C clears fired
          default: ;
        endcase
      end

      // ---- kick reloads and clears fired (pet the dog) ----
      if (kick) begin
        count_r <= reload_r;
        fired_r <= 1'b0;
      end
      // ---- countdown (kick takes priority over decrement above) ----
      else if (en_r && !fired_r) begin
        if (count_r == 32'h0) begin
          fired_r <= 1'b1;
          if (rsten_r) rst_req <= 1'b1;      // one-cycle reset request pulse
        end else begin
          count_r <= count_r - 32'h1;
        end
      end
    end
  end

  assign irq = fired_r && irqen_r;

  always_comb begin
    case (addr)
      5'h00:   rdata = {29'h0, rsten_r, irqen_r, en_r};
      5'h04:   rdata = reload_r;
      5'h0C:   rdata = count_r;
      5'h10:   rdata = {31'h0, fired_r};
      default: rdata = 32'h0;
    endcase
  end

endmodule

`default_nettype wire
