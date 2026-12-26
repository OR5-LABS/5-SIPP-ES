// ============================================================================
// five_sipp_es_prng.sv -- Deterministic pseudo-random number source (32-bit LFSR).
//
// NOT AN ENTROPY SOURCE.  The sequence starts from a fixed constant after every
// reset and is fully predictable: 32 output bits reveal the whole state.  It exists
// so that simulations are reproducible.  Never derive keys, nonces or masks from it.
// A product needs a real entropy source (with health tests) in its place.
//
// Memory map (offset within block base):
//   0x00 R  rand    — read pulls the next 32-bit word and advances the LFSR
//   0x04 W  seed    — write 32-bit reseed value
//   0x08 R  status  — bit 0: ready (always 1)
// ============================================================================

`default_nettype none

module five_sipp_es_prng (
  input  wire logic        clk, rst,
  input  wire logic [3:0]  addr,
  input  wire logic [31:0] wdata,
  input  wire logic        we, re,
  output logic [31:0] rdata
);

  // 32-bit maximal-length LFSR, taps (32,22,2,1).  Period 2^32-1.
  logic [31:0] lfsr;

  always_ff @(posedge clk) begin
    if (rst) begin
      lfsr <= 32'hDEADBEEF;
    end else if (we && addr[3:2] == 2'b01) begin
      // Reseed.  Zero is illegal for LFSR — coerce to 1.
      lfsr <= (wdata == 32'h0) ? 32'h1 : wdata;
    end else if (re && addr[3:2] == 2'b00) begin
      lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    end
  end

  always_comb begin
    case (addr[3:2])
      2'b00:   rdata = lfsr;
      2'b10:   rdata = 32'h1;          // status: always ready
      default: rdata = 32'h0;
    endcase
  end

endmodule

`default_nettype wire
