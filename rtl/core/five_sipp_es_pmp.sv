// ============================================================================
// five_sipp_es_pmp.sv — Physical Memory Protection check unit (8 entries)
//
// Inputs:
//   pmpcfg[i]  : 8-bit cfg byte:  bit7=L, [4:3]=A, bit2=X, bit1=W, bit0=R
//   pmpaddr[i] : 32-bit register (encodes addr[33:2] in the low 30 bits)
//
// For every byte of the access starting at addr (0..size-1) the first matching
// entry's permission bits are consulted. If no entry matches the access is
// allowed iff priv == M-mode. Locked entries enforce their RWX bits even on M.
// Returns combinationally.
// ============================================================================

`default_nettype none

module five_sipp_es_pmp
  import five_sipp_es_pkg::*;
(
  input  logic [7:0]  pmpcfg  [0:PMP_N-1],
  input  logic [31:0] pmpaddr [0:PMP_N-1],
  input  logic [31:0] addr,
  input  logic [1:0]  size_log2,   // 0=byte, 1=half, 2=word
  input  pmp_access_t acc,
  input  priv_t       priv,
  output logic        allow
);

  // The byte indexed `b` of the access touches address (addr + b).
  // The PMP encoded address fields are addr_phys[33:2] (i.e., 4-byte units).
  // For RV32, addr[33:2] sits in pmpaddr[31:0] but only the low 30 bits matter.

  function automatic logic byte_match(input int unsigned i,
                                      input logic [31:0] a);
    logic [29:0] this_addr30;
    logic [29:0] prev_addr30;
    logic [29:0] addr30;
    logic [1:0]  mode;
    logic [29:0] trailing;
    logic [29:0] mask;
    begin
      addr30      = a[31:2];
      this_addr30 = pmpaddr[i][29:0];
      prev_addr30 = (i == 0) ? 30'h0 : pmpaddr[i-1][29:0];
      mode        = pmpcfg[i][4:3];
      case (mode)
        PMP_OFF: byte_match = 1'b0;
        PMP_TOR: byte_match = ((a[31:0] >> 2) >= {2'b00, prev_addr30}) &&
                              ((a[31:0] >> 2) <  {2'b00, this_addr30});
        PMP_NA4: byte_match = (addr30 == this_addr30);
        PMP_NAPOT: begin
          trailing  = this_addr30 & (~(this_addr30 + 30'h1));
          mask      = ~trailing;
          byte_match = ((this_addr30 & mask) == (addr30 & mask));
        end
        default: byte_match = 1'b0;
      endcase
    end
  endfunction

  // Number of bytes touched
  logic [3:0] nbytes;
  always_comb begin
    case (size_log2)
      2'd0: nbytes = 4'd1;
      2'd1: nbytes = 4'd2;
      2'd2: nbytes = 4'd4;
      default: nbytes = 4'd4;
    endcase
  end

  // For each byte b in 0..3: find first matching entry, check perm.
  // The access is permitted only if every byte is permitted.
  logic       byte_allow [0:3];
  integer     b;
  integer     i;
  logic [7:0] cfg_b;
  logic       matched_b;
  logic       perm_b;

  always_comb begin
    for (b = 0; b < 4; b = b + 1) begin
      byte_allow[b] = 1'b0;
      matched_b     = 1'b0;
      cfg_b         = 8'h0;
      if (b < nbytes) begin
        // Search PMP entries 0..N-1 for first match
        for (i = 0; i < PMP_N; i = i + 1) begin
          if (!matched_b && pmpcfg[i][4:3] != PMP_OFF &&
              byte_match(i, addr + b[31:0])) begin
            matched_b = 1'b1;
            cfg_b     = pmpcfg[i];
          end
        end
        if (!matched_b) begin
          byte_allow[b] = (priv == PRIV_M);
        end else begin
          // M-mode with unlocked entry → always permitted
          if (priv == PRIV_M && !cfg_b[7]) begin
            byte_allow[b] = 1'b1;
          end else begin
            case (acc)
              PMP_ACC_R: perm_b = cfg_b[0];
              PMP_ACC_W: perm_b = cfg_b[1];
              PMP_ACC_X: perm_b = cfg_b[2];
              default:   perm_b = 1'b0;
            endcase
            byte_allow[b] = perm_b;
          end
        end
      end else begin
        byte_allow[b] = 1'b1;  // unused bytes always allow
      end
    end
  end

  assign allow = byte_allow[0] & byte_allow[1] & byte_allow[2] & byte_allow[3];

endmodule

`default_nettype wire
