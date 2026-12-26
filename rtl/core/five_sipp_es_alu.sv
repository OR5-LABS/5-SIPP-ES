// ============================================================================
// five_sipp_es_alu.sv — Combinational ALU (RV32IM + Zbb, single-cycle mul/div)
// ============================================================================

`default_nettype none

module five_sipp_es_alu
  import five_sipp_es_pkg::*;
(
  input  logic [31:0] a,
  input  logic [31:0] b,
  input  alu_op_t     op,
  output logic [31:0] result,
  output logic        zero
);

  logic signed [31:0] a_s, b_s;
  assign a_s = $signed(a);
  assign b_s = $signed(b);

  logic signed [63:0] mul_ss;
  logic        [63:0] mul_uu;
  logic signed [63:0] mul_su;
  assign mul_ss = $signed({{32{a[31]}}, a}) * $signed({{32{b[31]}}, b});
  assign mul_uu = {32'b0, a} * {32'b0, b};
  assign mul_su = $signed({{32{a[31]}}, a}) * $signed({33'b0, b});

  logic div_by_zero, div_overflow;
  assign div_by_zero  = (b == 32'h0);
  assign div_overflow = (a == 32'h8000_0000) && (b == 32'hFFFF_FFFF);

  // -------------------------------------------------------------------------
  // AI-native: signed int8x4 dot product (DOT8)
  //   Each operand is interpreted as four signed bytes packed into 32 bits.
  //   Result is the 32-bit signed sum of the four byte-wise products.
  //   Max absolute product per lane: 127*128 = 16256, sum bounded by 65024
  //   so a 17-bit accumulator suffices but we sign-extend to 32 bits.
  // -------------------------------------------------------------------------
  logic signed [7:0]  a_b0, a_b1, a_b2, a_b3;
  logic signed [7:0]  b_b0, b_b1, b_b2, b_b3;
  logic signed [16:0] dot8;
  assign a_b0 = a[ 7: 0]; assign a_b1 = a[15: 8];
  assign a_b2 = a[23:16]; assign a_b3 = a[31:24];
  assign b_b0 = b[ 7: 0]; assign b_b1 = b[15: 8];
  assign b_b2 = b[23:16]; assign b_b3 = b[31:24];
  assign dot8 = (a_b0 * b_b0) + (a_b1 * b_b1) + (a_b2 * b_b2) + (a_b3 * b_b3);

  // -------------------------------------------------------------------------
  // Zbb helpers (all combinational)
  //   clz/ctz  : 32 when the operand is zero, as the spec requires
  //   rol/ror  : rotate amount is b[4:0]; the complementary shift is taken
  //              modulo 32 so that a rotate by 0 is the identity
  //   orc.b    : each byte becomes 0xFF if any of its bits is set, else 0x00
  //   rev8     : byte-reverse of the whole 32-bit word (RV32 encoding)
  // -------------------------------------------------------------------------
  logic [5:0] clz_cnt, ctz_cnt, cpop_cnt;
  integer     clz_i, ctz_i, cpop_i;
  always_comb begin
    clz_cnt = 6'd32;
    for (clz_i = 31; clz_i >= 0; clz_i = clz_i - 1)
      if (a[clz_i] && (clz_cnt == 6'd32)) clz_cnt = 6'(31 - clz_i);
  end
  always_comb begin
    ctz_cnt = 6'd32;
    for (ctz_i = 0; ctz_i < 32; ctz_i = ctz_i + 1)
      if (a[ctz_i] && (ctz_cnt == 6'd32)) ctz_cnt = 6'(ctz_i);
  end
  always_comb begin
    cpop_cnt = 6'd0;
    for (cpop_i = 0; cpop_i < 32; cpop_i = cpop_i + 1)
      cpop_cnt = cpop_cnt + 6'(a[cpop_i]);
  end

  logic [4:0]  rot_amt, rot_comp;
  logic [31:0] rol_res, ror_res;
  assign rot_amt  = b[4:0];
  assign rot_comp = 5'd0 - b[4:0];          // (32 - amt) mod 32; 0 when amt == 0
  assign rol_res  = (a << rot_amt) | (a >> rot_comp);
  assign ror_res  = (a >> rot_amt) | (a << rot_comp);

  logic [31:0] orc_b_res, rev8_res;
  assign orc_b_res = {{8{|a[31:24]}}, {8{|a[23:16]}}, {8{|a[15:8]}}, {8{|a[7:0]}}};
  assign rev8_res  = {a[7:0], a[15:8], a[23:16], a[31:24]};

  always_comb begin
    result = 32'h0;
    unique case (op)
      ALU_ADD   : result = a + b;
      ALU_SUB   : result = a - b;
      ALU_AND   : result = a & b;
      ALU_OR    : result = a | b;
      ALU_XOR   : result = a ^ b;
      ALU_SLT   : result = {31'h0, (a_s < b_s)};
      ALU_SLTU  : result = {31'h0, (a   < b  )};
      ALU_SLL   : result = a << b[4:0];
      ALU_SRL   : result = a >> b[4:0];
      ALU_SRA   : result = $unsigned(a_s >>> b[4:0]);
      ALU_COPY_B: result = b;
      ALU_DOT8  : result = {{15{dot8[16]}}, dot8};
      ALU_MUL   : result = mul_ss[31:0];
      ALU_MULH  : result = mul_ss[63:32];
      ALU_MULHSU: result = mul_su[63:32];
      ALU_MULHU : result = mul_uu[63:32];
      // DIV/REM are handled by the multi-cycle five_sipp_es_divider.
      // ---- Zbb ----
      ALU_ANDN  : result = a & ~b;
      ALU_ORN   : result = a | ~b;
      ALU_XNOR  : result = ~(a ^ b);
      ALU_CLZ   : result = {26'h0, clz_cnt};
      ALU_CTZ   : result = {26'h0, ctz_cnt};
      ALU_CPOP  : result = {26'h0, cpop_cnt};
      ALU_MAX   : result = (a_s <  b_s) ? b : a;
      ALU_MAXU  : result = (a   <  b  ) ? b : a;
      ALU_MIN   : result = (a_s <  b_s) ? a : b;
      ALU_MINU  : result = (a   <  b  ) ? a : b;
      ALU_SEXT_B: result = {{24{a[7]}},  a[7:0]};
      ALU_SEXT_H: result = {{16{a[15]}}, a[15:0]};
      ALU_ZEXT_H: result = {16'h0,       a[15:0]};
      ALU_ROL   : result = rol_res;
      ALU_ROR   : result = ror_res;
      ALU_ORC_B : result = orc_b_res;
      ALU_REV8  : result = rev8_res;
      default   : result = 32'h0;
    endcase
  end

  assign zero = (result == 32'h0);

endmodule

// Restoring divider, one quotient bit per cycle, skipping the dividend's
// leading zeros.  `done` stays high until the pipeline consumes the result.
module five_sipp_es_divider (
  input  logic        clk, rst,
  input  logic        start, kill, hold,
  input  logic        is_signed, is_rem,
  input  logic [31:0] a, b,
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
