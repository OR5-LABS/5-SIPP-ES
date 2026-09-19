// ============================================================================
// vajra_alu.sv — Combinational ALU (RV32IM, single-cycle mul/div)
// ============================================================================

`default_nettype none

module vajra_alu
  import vajra_pkg::*;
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
      ALU_DIV   : result = div_by_zero  ? 32'hFFFF_FFFF :
                           div_overflow ? 32'h8000_0000 :
                                          $unsigned(a_s / b_s);
      ALU_DIVU  : result = div_by_zero  ? 32'hFFFF_FFFF : (a / b);
      ALU_REM   : result = div_by_zero  ? a :
                           div_overflow ? 32'h0 :
                                          $unsigned(a_s % b_s);
      ALU_REMU  : result = div_by_zero  ? a : (a % b);
      default   : result = 32'h0;
    endcase
  end

  assign zero = (result == 32'h0);

endmodule

`default_nettype wire
