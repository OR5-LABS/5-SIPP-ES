// ============================================================================
// five_sipp_es_alu.sv -- Combinational ALU (RV32I + single-cycle part of Zbb) and the
//                      iterative divider.
//
// One adder/subtractor (also the comparisons), one right shifter (left shifts and
// rotates run through it bit-reversed) and one logic unit, joined by an AND-OR mux.
// MUL*, DOT8 and CLZ/CTZ/CPOP are finished in the MEM stage of five_sipp_es_core.
// ============================================================================

`default_nettype none

module five_sipp_es_alu
  import five_sipp_es_pkg::*;
(
  input  wire logic [31:0] a,
  input  wire logic [31:0] b,
  input  wire alu_op_t     op,
  output logic [31:0] result
);

  function automatic logic [31:0] rev(input logic [31:0] v);
    for (int i = 0; i < 32; i++) rev[i] = v[31-i];
  endfunction

  // ---- adder / comparator ----------------------------------------------------
  wire        cmp_s = (op == ALU_SLT)  || (op == ALU_MIN)  || (op == ALU_MAX);
  wire        cmp_u = (op == ALU_SLTU) || (op == ALU_MINU) || (op == ALU_MAXU);
  wire        sub   = (op == ALU_SUB) || cmp_s || cmp_u;
  wire [32:0] sum   = {1'b0, a} + {1'b0, b ^ {32{sub}}} + {32'h0, sub};
  wire        ltu   = !sum[32];
  wire        lt    = (cmp_s && (a[31] != b[31])) ? a[31] : ltu;

  // ---- shifter ----------------------------------------------------------------
  wire        left  = (op == ALU_SLL) || (op == ALU_ROL);
  wire        rot   = (op == ALU_ROL) || (op == ALU_ROR);
  wire [31:0] shin  = left ? rev(a) : a;
  wire [31:0] shhi  = rot ? shin : {32{(op == ALU_SRA) && a[31]}};
  wire [31:0] shr   = 32'({shhi, shin} >> b[4:0]);
  wire [31:0] shout = left ? rev(shr) : shr;

  // ---- logic and byte operations -------------------------------------------------
  wire [31:0] bl     = b ^ {32{(op == ALU_ANDN) || (op == ALU_ORN) || (op == ALU_XNOR)}};
  wire        pick_a = lt ^ ((op == ALU_MAX) || (op == ALU_MAXU));
  logic [31:0] misc;
  always_comb begin
    case (op)
      ALU_AND, ALU_ANDN: misc = a & bl;
      ALU_OR,  ALU_ORN : misc = a | bl;
      ALU_XOR, ALU_XNOR: misc = a ^ bl;
      ALU_COPY_B: misc = b;
      ALU_SEXT_B: misc = {{24{a[7]}},  a[7:0]};
      ALU_SEXT_H: misc = {{16{a[15]}}, a[15:0]};
      ALU_ZEXT_H: misc = {16'h0,       a[15:0]};
      ALU_ORC_B : misc = {{8{|a[31:24]}}, {8{|a[23:16]}}, {8{|a[15:8]}}, {8{|a[7:0]}}};
      ALU_REV8  : misc = {a[7:0], a[15:8], a[23:16], a[31:24]};
      default   : misc = 32'h0;
    endcase
  end

  wire s_add = (op == ALU_ADD) || (op == ALU_SUB);
  wire s_sh  = left || rot || (op == ALU_SRL) || (op == ALU_SRA);
  wire s_slt = (op == ALU_SLT) || (op == ALU_SLTU);
  wire s_mm  = (op == ALU_MIN) || (op == ALU_MINU) || (op == ALU_MAX) || (op == ALU_MAXU);
  assign result = ({32{s_add}} & sum[31:0]) | ({32{s_sh}} & shout) | {31'h0, s_slt & lt} |
                  ({32{s_mm}} & (pick_a ? a : b)) | misc;

endmodule

// ----------------------------------------------------------------------------
// CLZ / CTZ / CPOP, evaluated in MEM from a registered operand.
// ----------------------------------------------------------------------------
module five_sipp_es_bitcount (
  input  wire logic [31:0] a,          // operand (bit-reversed by the core for CTZ)
  input  wire logic        cpop,
  output logic [5:0]  count
);
  // leading zeros: one-hot free binary search
  wire        z16 = (a[31:16] == 16'h0);
  wire [15:0] h16 = z16 ? a[15:0] : a[31:16];
  wire        z8  = (h16[15:8] == 8'h0);
  wire [7:0]  h8  = z8 ? h16[7:0] : h16[15:8];
  wire        z4  = (h8[7:4] == 4'h0);
  wire [3:0]  h4  = z4 ? h8[3:0] : h8[7:4];
  wire        z2  = (h4[3:2] == 2'b00);
  wire [1:0]  h2  = z2 ? h4[1:0] : h4[3:2];
  wire        all0 = (h2 == 2'b00);
  wire [5:0]  lz  = all0 ? 6'd32 : {1'b0, z16, z8, z4, z2, !h2[1]};

  logic [5:0] pc;
  always_comb begin
    pc = 6'd0;
    for (int i = 0; i < 32; i++) pc = pc + 6'(a[i]);
  end
  assign count = cpop ? pc : lz;
endmodule

// Restoring divider, one quotient bit per cycle, skipping the dividend's
// leading zeros.  `done` stays high until the pipeline consumes the result.
module five_sipp_es_divider (
  input  wire logic        clk, rst,
  input  wire logic        start, kill, hold,
  input  wire logic        is_signed, is_rem,
  input  wire logic [31:0] a, b,
  output logic        done,
  output logic [31:0] result
);
  typedef enum logic [1:0] { S_IDLE, S_NORM, S_RUN, S_DONE } state_e;
  state_e      state;
  logic [31:0] num, den, quo, rem;
  logic [4:0]  idx, msb;
  logic        neg_q, neg_r, by_zero, want_rem;

  always_comb begin
    msb = 5'd0;
    for (int i = 1; i < 32; i++) if (num[i]) msb = 5'(i);
  end

  wire [32:0] shifted = {rem, num[idx]};
  wire        fits    = shifted >= {1'b0, den};
  wire [32:0] diff    = shifted - {1'b0, den};

  always_ff @(posedge clk) begin
    if (rst || kill) state <= S_IDLE;
    else case (state)
      S_IDLE: if (start) begin
        num      <= (is_signed && a[31]) ? -a : a;
        den      <= (is_signed && b[31]) ? -b : b;
        neg_q    <= is_signed && (a[31] ^ b[31]);
        neg_r    <= is_signed && a[31];
        by_zero  <= (b == 32'd0);
        want_rem <= is_rem;
        quo      <= 32'd0;
        rem      <= 32'd0;
        state    <= S_NORM;
      end
      S_NORM: begin idx <= msb; state <= S_RUN; end
      S_RUN: begin
        rem <= fits ? diff[31:0] : shifted[31:0];
        quo <= {quo[30:0], fits};
        if (idx == 5'd0) state <= S_DONE;
        else             idx   <= idx - 5'd1;
      end
      S_DONE: if (!hold) state <= S_IDLE;
    endcase
  end

  assign done   = (state == S_DONE);
  assign result = want_rem ? (neg_r ? -rem : rem)
                : by_zero  ? 32'hFFFF_FFFF
                : (neg_q ? -quo : quo);
endmodule

`default_nettype wire
