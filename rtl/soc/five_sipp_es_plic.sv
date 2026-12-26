// ============================================================================
// five_sipp_es_plic.sv — Minimal Platform-Level Interrupt Controller
// Supports up to 8 sources; one hart, two contexts (M and S).
//
// Memory map (offset within PLIC base):
//   0x000004 + 4*(id-1) : priority[id]   (4-bit value)
//   0x001000            : pending[31:0]  (RO, bits 1..8)
//   0x002000            : M-enable bits  (RW)
//   0x002080            : S-enable bits  (RW)
//   0x200000            : M-threshold
//   0x200004            : M-claim/complete
//   0x201000            : S-threshold
//   0x201004            : S-claim/complete
//
// On claim read: returns highest-priority pending+enabled source id (or 0)
// and atomically clears that source's pending bit.
// On complete write: marks the source as serviced (no gating in this minimal
// implementation — claim already clears pending).
// ============================================================================

`default_nettype none

module five_sipp_es_plic #(
  parameter int N_SOURCES = 8
)(
  input  wire logic        clk, rst,
  input  wire logic [23:0] addr,         // PLIC-local offset
  input  wire logic [31:0] wdata,
  input  wire logic        we,
  input  wire logic        re,
  output logic [31:0] rdata,
  // Source-side interrupt requests (level-triggered)
  input  wire logic [N_SOURCES-1:0] src,
  // Targets
  output logic        meip,
  output logic        seip
);

  // Forward decls -- declared here (top of module) to satisfy strict SV
  // elaborators (slang, Vivado XSV2012) that the always_ff below uses.
  logic [3:0]   claim_m_id, claim_s_id;
  logic [3:0]   best_pri_m, best_pri_s;

  // --------------------------------------------------------------------------
  // Internal state — index 0 is unused, sources are 1..N_SOURCES
  // --------------------------------------------------------------------------
  logic [3:0]  prio_r [0:N_SOURCES];     // 4-bit priority
  logic        pend_r [0:N_SOURCES];     // pending bit
  logic [N_SOURCES:0] enab_m_r;          // M-context enable mask
  logic [N_SOURCES:0] enab_s_r;          // S-context enable mask
  logic [3:0]  th_m_r, th_s_r;

  // Latch sources into pending (sticky until claimed)
  integer i;
  always_ff @(posedge clk) begin
    if (rst) begin
      for (i = 0; i <= N_SOURCES; i = i + 1) begin
        prio_r[i] <= 4'h0;
        pend_r[i] <= 1'b0;
      end
      enab_m_r <= '0; enab_s_r <= '0;
      th_m_r   <= 4'h0; th_s_r <= 4'h0;
    end else begin
      // Sample new requests
      for (i = 1; i <= N_SOURCES; i = i + 1) begin
        if (src[i-1]) pend_r[i] <= 1'b1;
      end

      // Register writes
      if (we) begin
        casez (addr)
          24'h00_0004, 24'h00_0008, 24'h00_000C, 24'h00_0010,
          24'h00_0014, 24'h00_0018, 24'h00_001C, 24'h00_0020: begin
            prio_r[addr[7:2]] <= wdata[3:0];
          end
          24'h00_2000: enab_m_r[N_SOURCES:0] <= wdata[N_SOURCES:0];
          24'h00_2080: enab_s_r[N_SOURCES:0] <= wdata[N_SOURCES:0];
          24'h20_0000: th_m_r <= wdata[3:0];
          24'h20_1000: th_s_r <= wdata[3:0];
          24'h20_0004: begin
            // M-complete: this minimal model already cleared pending on claim,
            // so nothing more to do.
          end
          24'h20_1004: begin
            // S-complete: same.
          end
          default: ;
        endcase
      end

      // Read with side effect: claim — clear pending of returned source
      if (re) begin
        case (addr)
          24'h20_0004: pend_r[claim_m_id] <= 1'b0;
          24'h20_1004: pend_r[claim_s_id] <= 1'b0;
          default: ;
        endcase
      end
    end
  end

  // (claim_m_id, claim_s_id, best_pri_m, best_pri_s hoisted to top.)
  integer       j;

  // --------------------------------------------------------------------------
  // Combinational claim computation: highest-priority pending+enabled+>thresh
  // Returns source id (1..N) or 0 if none.
  //
  // (claim_m_id / claim_s_id / best_pri_m / best_pri_s / j hoisted above to
  // satisfy strict SV elaborators -- see "Forward decls for slang" below.)
  // --------------------------------------------------------------------------

  always_comb begin
    claim_m_id = 4'h0;
    best_pri_m = 4'h0;
    for (j = 1; j <= N_SOURCES; j = j + 1) begin
      if (pend_r[j] && enab_m_r[j] && prio_r[j] > th_m_r && prio_r[j] > best_pri_m) begin
        best_pri_m = prio_r[j];
        claim_m_id = j[3:0];
      end
    end

    claim_s_id = 4'h0;
    best_pri_s = 4'h0;
    for (j = 1; j <= N_SOURCES; j = j + 1) begin
      if (pend_r[j] && enab_s_r[j] && prio_r[j] > th_s_r && prio_r[j] > best_pri_s) begin
        best_pri_s = prio_r[j];
        claim_s_id = j[3:0];
      end
    end
  end

  assign meip = (claim_m_id != 4'h0);
  assign seip = (claim_s_id != 4'h0);

  // --------------------------------------------------------------------------
  // Read mux
  // --------------------------------------------------------------------------
  logic [31:0] pend_bits;
  always_comb begin
    pend_bits = 32'h0;
    for (j = 1; j <= N_SOURCES; j = j + 1) pend_bits[j] = pend_r[j];
  end

  always_comb begin
    casez (addr)
      24'h00_0004, 24'h00_0008, 24'h00_000C, 24'h00_0010,
      24'h00_0014, 24'h00_0018, 24'h00_001C, 24'h00_0020:
                            rdata = {28'h0, prio_r[addr[7:2]]};
      24'h00_1000:          rdata = pend_bits;
      24'h00_2000:          rdata = {{(32-N_SOURCES-1){1'b0}}, enab_m_r};
      24'h00_2080:          rdata = {{(32-N_SOURCES-1){1'b0}}, enab_s_r};
      24'h20_0000:          rdata = {28'h0, th_m_r};
      24'h20_1000:          rdata = {28'h0, th_s_r};
      24'h20_0004:          rdata = {28'h0, claim_m_id};
      24'h20_1004:          rdata = {28'h0, claim_s_id};
      default:              rdata = 32'h0;
    endcase
  end

endmodule

`default_nettype wire
