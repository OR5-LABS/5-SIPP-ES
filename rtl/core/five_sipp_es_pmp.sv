// ============================================================================
// five_sipp_es_pmp.sv -- Physical Memory Protection lookup for one aligned word.
//
//   pmpcfg[i]  : bit7=L, [4:3]=A, bit2=X, bit1=W, bit0=R
//   pmpaddr[i] : address bits [33:2]; bits [31:30] are above the 32-bit space
//
// The PMP granularity is 4 bytes, so every byte of a word has the same result.
// Data accesses are naturally aligned (misaligned ones trap first) and need one
// lookup; an instruction that spans two words is looked up twice by the core.
// The lowest-numbered matching entry decides. No match: M-mode only. An unlocked
// entry does not restrict M-mode.
// ============================================================================

`default_nettype none

module five_sipp_es_pmp
  import five_sipp_es_pkg::*;
(
  input  wire logic [PMP_N-1:0][7:0]  pmpcfg,
  input  wire logic [PMP_N-1:0][31:0] pmpaddr,
  input  wire logic [31:2] addr,
  input  wire priv_t       priv,
  output logic        allow_r, allow_w, allow_x
);

  logic [PMP_N-1:0] match;
  always_comb begin
    for (int i = 0; i < PMP_N; i++) begin
      logic [29:0] top, bot, dontcare;
      top      = pmpaddr[i][29:0];
      bot      = (i == 0) ? 30'h0 : pmpaddr[(i == 0) ? 0 : i-1][29:0];
      // NAPOT: the trailing ones and the zero above them are not compared
      dontcare = top ^ (top + 30'h1);
      unique case (pmpcfg[i][4:3])
        PMP_TOR:   match[i] = (addr >= bot) && (addr < top);
        PMP_NA4:   match[i] = (addr == top);
        PMP_NAPOT: match[i] = ((addr | dontcare) == (top | dontcare));
        default:   match[i] = 1'b0;
      endcase
    end
  end

  always_comb begin
    {allow_x, allow_w, allow_r} = {3{priv == PRIV_M}};
    for (int i = PMP_N-1; i >= 0; i--)
      if (match[i])
        {allow_x, allow_w, allow_r} = (priv == PRIV_M && !pmpcfg[i][7]) ? 3'b111 : pmpcfg[i][2:0];
  end

endmodule

`default_nettype wire
