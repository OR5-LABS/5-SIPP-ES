// ============================================================================
// five_sipp_es_clic.sv — Core-Local Interrupt Controller (RISC-V CLIC / NVIC analog)
//
// Per-interrupt-id state (N_IRQ ids, 0..N_IRQ-1):
//   clicintip [id]  pending  (sticky: set by SW-trigger write, cleared on accept)
//   clicintie [id]  enable
//   clicintctl[id]  priority/level (8-bit; higher value = higher level)
//
// Memory map (offset within CLIC base 0x0300_0000):
//   0x0000 + id*4 : clicintip [id]  (bit 0)     RW  (write 1 sets pending)
//   0x0400 + id*4 : clicintie [id]  (bit 0)     RW
//   0x0800 + id*4 : clicintctl[id]  (bits 7:0)  RW
//
// The controller continuously computes the highest-level pending+enabled
// interrupt.  It is offered to the core ONLY when its level strictly exceeds the
// core's current running interrupt level `mil_in` — this is what implements
// level-based PREEMPTION (a higher level preempts a running lower handler;
// equal/lower does not).  When the core accepts an interrupt it pulses
// `claim` with `claim_id`, which clears that id's pending bit.
// ============================================================================

`default_nettype none

module five_sipp_es_clic #(
  parameter int N_IRQ = 8            // number of CLIC interrupt ids
)(
  input  wire logic        clk, rst,

  // Data-bus register interface
  input  wire logic [15:0] addr,          // CLIC-local byte offset
  input  wire logic [31:0] wdata,
  input  wire logic        we,
  output logic [31:0] rdata,

  // Core-facing interrupt offer
  input  wire logic [7:0]  mil_in,        // core's current running interrupt level
  output logic        irq,           // an interrupt is offered (already level-gated)
  output logic [3:0]  irq_id,        // its id
  output logic [7:0]  irq_level,     // its level (= clicintctl of that id)

  // Accept handshake from core (one-cycle pulse) — clears that id's pending
  input  wire logic        claim,
  input  wire logic [3:0]  claim_id
);

  localparam int IDW = 4;            // id width (N_IRQ <= 16)

  logic          ip_r  [0:N_IRQ-1];
  logic          ie_r  [0:N_IRQ-1];
  logic [7:0]    ctl_r [0:N_IRQ-1];

  // --------------------------------------------------------------------------
  // Highest-level pending+enabled interrupt (combinational scan)
  // --------------------------------------------------------------------------
  logic [7:0]  best_level;
  logic [IDW-1:0] best_id;
  logic        any_pend;
  integer      k;
  always_comb begin
    best_level = 8'h00;
    best_id    = '0;
    any_pend   = 1'b0;
    for (k = 0; k < N_IRQ; k = k + 1) begin
      if (ip_r[k] && ie_r[k] && (ctl_r[k] > best_level)) begin
        best_level = ctl_r[k];
        best_id    = k[IDW-1:0];
        any_pend   = 1'b1;
      end
    end
  end

  // Level-gated offer: only preempt when strictly higher than running level.
  assign irq       = any_pend && (best_level > mil_in);
  assign irq_id    = {{(4-IDW){1'b0}}, best_id};
  assign irq_level = best_level;

  // --------------------------------------------------------------------------
  // Sequential register file + pending set/clear
  // --------------------------------------------------------------------------
  integer m;
  logic          sel_ip, sel_ie, sel_ctl;
  logic [IDW-1:0] widx;
  always_comb begin
    // address decode: [0x000..0x3FF]=ip, [0x400..0x7FF]=ie, [0x800..0xBFF]=ctl
    sel_ip  = (addr[15:10] == 6'b000000);   // 0x0000..0x03FF
    sel_ie  = (addr[15:10] == 6'b000001);   // 0x0400..0x07FF
    sel_ctl = (addr[15:10] == 6'b000010);   // 0x0800..0x0BFF
    widx    = addr[IDW+1:2];
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      for (m = 0; m < N_IRQ; m = m + 1) begin
        ip_r[m]  <= 1'b0;
        ie_r[m]  <= 1'b0;
        ctl_r[m] <= 8'h00;
      end
    end else begin
      // Register writes
      if (we) begin
        if (sel_ip  && (widx < N_IRQ)) ip_r [widx] <= wdata[0];
        if (sel_ie  && (widx < N_IRQ)) ie_r [widx] <= wdata[0];
        if (sel_ctl && (widx < N_IRQ)) ctl_r[widx] <= wdata[7:0];
      end
      // Accept: clear pending of the claimed id (takes priority over a
      // concurrent SW write to the same ip bit — accept always wins).
      if (claim && (claim_id < N_IRQ[3:0]))
        ip_r[claim_id] <= 1'b0;
    end
  end

  // --------------------------------------------------------------------------
  // Read mux
  // --------------------------------------------------------------------------
  logic [IDW-1:0] ridx;
  always_comb begin
    ridx  = addr[IDW+1:2];
    rdata = 32'h0;
    if (sel_ip  && (ridx < N_IRQ)) rdata = {31'h0, ip_r[ridx]};
    else if (sel_ie  && (ridx < N_IRQ)) rdata = {31'h0, ie_r[ridx]};
    else if (sel_ctl && (ridx < N_IRQ)) rdata = {24'h0, ctl_r[ridx]};
  end

endmodule

`default_nettype wire
