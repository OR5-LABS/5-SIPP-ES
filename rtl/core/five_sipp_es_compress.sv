// ============================================================================
// five_sipp_es_compress.sv -- RV32C + Zcb 16-bit -> 32-bit instruction expander
// (combinational).
//
// Implements every RV32C instruction of the ratified C extension for a core
// without F/D:
//   Q0: C.ADDI4SPN C.LW C.SW
//   Q1: C.NOP/C.ADDI C.JAL C.LI C.ADDI16SP C.LUI C.SRLI C.SRAI C.ANDI
//       C.SUB C.XOR C.OR C.AND C.J C.BEQZ C.BNEZ
//   Q2: C.SLLI C.LWSP C.JR C.MV C.EBREAK C.JALR C.ADD C.SWSP
// plus every instruction of the ratified Zcb extension, each expanded to the
// 32-bit instruction it is defined to be equivalent to:
//   Q0: C.LBU C.LHU C.LH C.SB C.SH
//   Q1: C.ZEXT.B (andi rd,rd,255)  C.SEXT.B  C.ZEXT.H  C.SEXT.H (Zbb)
//       C.NOT (xori rd,rd,-1)      C.MUL (M)
// C.ZEXT.W is RV64-only and is not implemented.
// Reserved encodings, the all-zero instruction, RV64/RV128-only encodings,
// the F/D load/store encodings (C.FLW/C.FSW/C.FLD/C.FSD and the SP forms --
// 5-SIPP-ES has no F or D) and the shamt[5]=1 shifts (custom on RV32) raise
// `illegal` and expand to 32'h0 (itself an illegal instruction).  HINT
// encodings (e.g. C.ADDI with imm 0, C.LI/C.LUI/C.MV/C.ADD/C.SLLI with rd=x0,
// shifts by 0) expand to the corresponding base instruction, which has no
// architectural effect, as the spec requires.
//
// `is_compressed` is true when instr16[1:0] != 2'b11; `instr32` and `illegal`
// are only meaningful in that case.  It is the single source of truth for the
// instruction length in IF, so it is written as an if (not as a compare) to
// keep it defined when simulation fetches uninitialized (X) memory past the
// end of a program: the fetch then still advances the PC by 2.
// ============================================================================

`default_nettype none

module five_sipp_es_compress (
  input  wire logic [15:0] instr16,
  output logic [31:0] instr32,
  output logic        is_compressed,
  output logic        illegal
);

  localparam logic [6:0] OPC_LOAD   = 7'b000_0011;
  localparam logic [6:0] OPC_OPIMM  = 7'b001_0011;
  localparam logic [6:0] OPC_STORE  = 7'b010_0011;
  localparam logic [6:0] OPC_OP     = 7'b011_0011;
  localparam logic [6:0] OPC_LUI    = 7'b011_0111;
  localparam logic [6:0] OPC_BRANCH = 7'b110_0011;
  localparam logic [6:0] OPC_JALR   = 7'b110_0111;
  localparam logic [6:0] OPC_JAL    = 7'b110_1111;
  localparam logic [31:0] EBREAK    = 32'h0010_0073;

  // ---- 32-bit instruction formats ------------------------------------------
  function automatic logic [31:0] enc_i(input logic [11:0] imm, input logic [4:0] rs1,
                                        input logic [2:0] f3, input logic [4:0] rd,
                                        input logic [6:0] op);
    enc_i = {imm, rs1, f3, rd, op};
  endfunction

  function automatic logic [31:0] enc_s(input logic [11:0] imm, input logic [4:0] rs2,
                                        input logic [4:0] rs1, input logic [2:0] f3);
    enc_s = {imm[11:5], rs2, rs1, f3, imm[4:0], OPC_STORE};
  endfunction

  function automatic logic [31:0] enc_r(input logic [6:0] f7, input logic [4:0] rs2,
                                        input logic [4:0] rs1, input logic [2:0] f3,
                                        input logic [4:0] rd);
    enc_r = {f7, rs2, rs1, f3, rd, OPC_OP};
  endfunction

  function automatic logic [31:0] enc_b(input logic [12:1] imm, input logic [4:0] rs1,
                                        input logic [2:0] f3);
    enc_b = {imm[12], imm[10:5], 5'd0, rs1, f3, imm[4:1], imm[11], OPC_BRANCH};
  endfunction

  function automatic logic [31:0] enc_j(input logic [20:1] imm, input logic [4:0] rd);
    enc_j = {imm[20], imm[10:1], imm[11], imm[19:12], rd, OPC_JAL};
  endfunction

  // ---- fields ----------------------------------------------------------------
  logic [1:0]  op;
  logic [2:0]  f3;
  logic [4:0]  rd, rs2, rdp, rs2p;     // rd/rs1 full, rs2 full, rd'/rs1', rs2'/rd'
  logic [11:0] imm6;                   // CI 6-bit signed immediate, sign-extended
  logic [11:0] uimm_lw;                // C.LW/C.SW offset
  logic [11:0] uimm_b, uimm_h;         // C.LBU/C.SB and C.LH/C.LHU/C.SH offsets
  logic [11:0] uimm_4spn;              // C.ADDI4SPN
  logic [11:0] imm_16sp;               // C.ADDI16SP
  logic [11:0] uimm_lwsp, uimm_swsp;
  logic [20:1] off_j;                  // C.J/C.JAL offset (bit 0 is always 0)
  logic [12:1] off_b;                  // C.BEQZ/C.BNEZ offset (bit 0 is always 0)
  logic [19:0] imm_lui;

  assign op    = instr16[1:0];
  assign f3    = instr16[15:13];
  assign rd    = instr16[11:7];
  assign rs2   = instr16[6:2];
  assign rdp   = {2'b01, instr16[9:7]};
  assign rs2p  = {2'b01, instr16[4:2]};

  assign imm6      = {{7{instr16[12]}}, instr16[6:2]};
  assign uimm_lw   = {5'b0, instr16[5], instr16[12:10], instr16[6], 2'b00};
  assign uimm_b    = {10'b0, instr16[5], instr16[6]};   // Zcb byte offset  (0..3)
  assign uimm_h    = {10'b0, instr16[5], 1'b0};         // Zcb halfword offset (0 or 2)
  assign uimm_4spn = {2'b0, instr16[10:7], instr16[12:11], instr16[5], instr16[6], 2'b00};
  assign imm_16sp  = {{3{instr16[12]}}, instr16[4:3], instr16[5], instr16[2], instr16[6], 4'b0000};
  assign uimm_lwsp = {4'b0, instr16[3:2], instr16[12], instr16[6:4], 2'b00};
  assign uimm_swsp = {4'b0, instr16[8:7], instr16[12:9], 2'b00};
  assign off_j     = {{10{instr16[12]}}, instr16[8], instr16[10:9], instr16[6], instr16[7],
                      instr16[2], instr16[11], instr16[5:3]};
  assign off_b     = {{5{instr16[12]}}, instr16[6:5], instr16[2], instr16[11:10],
                      instr16[4:3]};
  assign imm_lui   = {{15{instr16[12]}}, instr16[6:2]};

  always_comb begin
    is_compressed = 1'b1;
    if (op == 2'b11) is_compressed = 1'b0;
  end

  always_comb begin
    instr32 = 32'h0;
    illegal = 1'b0;
    case (op)
      // ---------------------------------------------------------------- Q0
      2'b00: case (f3)
        3'b000: begin                                   // C.ADDI4SPN
          if (uimm_4spn == 12'h0) illegal = 1'b1;       // incl. all-zero instr
          else instr32 = enc_i(uimm_4spn, 5'd2, 3'b000, rs2p, OPC_OPIMM);
        end
        3'b010: instr32 = enc_i(uimm_lw, rdp, 3'b010, rs2p, OPC_LOAD);   // C.LW
        3'b110: instr32 = enc_s(uimm_lw, rs2p, rdp, 3'b010);             // C.SW
        3'b100: case (instr16[12:10])                                    // Zcb
          3'b000: instr32 = enc_i(uimm_b, rdp, 3'b100, rs2p, OPC_LOAD);  // C.LBU
          3'b001: instr32 = enc_i(uimm_h, rdp,                           // C.LH / C.LHU
                                  instr16[6] ? 3'b001 : 3'b101, rs2p, OPC_LOAD);
          3'b010: instr32 = enc_s(uimm_b, rs2p, rdp, 3'b000);            // C.SB
          3'b011: begin                                                  // C.SH
            if (instr16[6]) illegal = 1'b1;          // reserved
            else instr32 = enc_s(uimm_h, rs2p, rdp, 3'b001);
          end
          default: illegal = 1'b1;   // funct6 1001xx: reserved
        endcase
        default: illegal = 1'b1;   // C.FLD C.FLW C.FSD C.FSW, reserved
      endcase

      // ---------------------------------------------------------------- Q1
      2'b01: case (f3)
        3'b000: instr32 = enc_i(imm6, rd, 3'b000, rd, OPC_OPIMM);        // C.ADDI / C.NOP
        3'b001: instr32 = enc_j(off_j, 5'd1);                            // C.JAL
        3'b010: instr32 = enc_i(imm6, 5'd0, 3'b000, rd, OPC_OPIMM);      // C.LI
        3'b011: begin
          if (rd == 5'd2) begin                                          // C.ADDI16SP
            if (imm_16sp == 12'h0) illegal = 1'b1;
            else instr32 = enc_i(imm_16sp, 5'd2, 3'b000, 5'd2, OPC_OPIMM);
          end else begin                                                 // C.LUI
            if (imm_lui == 20'h0) illegal = 1'b1;
            else instr32 = {imm_lui, rd, OPC_LUI};
          end
        end
        3'b100: case (instr16[11:10])
          2'b00: begin                                                   // C.SRLI
            if (instr16[12]) illegal = 1'b1;
            else instr32 = enc_i({7'b000_0000, instr16[6:2]}, rdp, 3'b101, rdp, OPC_OPIMM);
          end
          2'b01: begin                                                   // C.SRAI
            if (instr16[12]) illegal = 1'b1;
            else instr32 = enc_i({7'b010_0000, instr16[6:2]}, rdp, 3'b101, rdp, OPC_OPIMM);
          end
          2'b10: instr32 = enc_i(imm6, rdp, 3'b111, rdp, OPC_OPIMM);     // C.ANDI
          default: begin
            if (instr16[12]) case (instr16[6:5])       // Zcb (funct6 = 100111)
              2'b10: instr32 = enc_r(7'b000_0001, rs2p, rdp, 3'b000, rdp); // C.MUL
              2'b11: case (instr16[4:2])
                3'b000: instr32 = enc_i(12'h0FF, rdp, 3'b111, rdp, OPC_OPIMM); // C.ZEXT.B: andi rd,rd,255
                3'b001: instr32 = enc_i(12'b0110000_00100, rdp, 3'b001, rdp, OPC_OPIMM); // C.SEXT.B
                3'b010: instr32 = enc_r(7'b000_0100, 5'd0, rdp, 3'b100, rdp);  // C.ZEXT.H (Zbb zext.h)
                3'b011: instr32 = enc_i(12'b0110000_00101, rdp, 3'b001, rdp, OPC_OPIMM); // C.SEXT.H
                3'b101: instr32 = enc_i(12'hFFF, rdp, 3'b100, rdp, OPC_OPIMM); // C.NOT: xori rd,rd,-1
                default: illegal = 1'b1;  // 100 = C.ZEXT.W (RV64 only), 110/111 reserved
              endcase
              default: illegal = 1'b1;    // C.SUBW / C.ADDW (RV64 only)
            endcase
            else case (instr16[6:5])
              2'b00: instr32 = enc_r(7'b010_0000, rs2p, rdp, 3'b000, rdp); // C.SUB
              2'b01: instr32 = enc_r(7'b000_0000, rs2p, rdp, 3'b100, rdp); // C.XOR
              2'b10: instr32 = enc_r(7'b000_0000, rs2p, rdp, 3'b110, rdp); // C.OR
              default: instr32 = enc_r(7'b000_0000, rs2p, rdp, 3'b111, rdp); // C.AND
            endcase
          end
        endcase
        3'b101: instr32 = enc_j(off_j, 5'd0);                            // C.J
        3'b110: instr32 = enc_b(off_b, rdp, 3'b000);                     // C.BEQZ
        default: instr32 = enc_b(off_b, rdp, 3'b001);                    // C.BNEZ
      endcase

      // ---------------------------------------------------------------- Q2
      2'b10: case (f3)
        3'b000: begin                                                    // C.SLLI
          if (instr16[12]) illegal = 1'b1;
          else instr32 = enc_i({7'b000_0000, instr16[6:2]}, rd, 3'b001, rd, OPC_OPIMM);
        end
        3'b010: begin                                                    // C.LWSP
          if (rd == 5'd0) illegal = 1'b1;
          else instr32 = enc_i(uimm_lwsp, 5'd2, 3'b010, rd, OPC_LOAD);
        end
        3'b100: begin
          if (!instr16[12]) begin
            if (rs2 == 5'd0) begin                                       // C.JR
              if (rd == 5'd0) illegal = 1'b1;
              else instr32 = enc_i(12'h0, rd, 3'b000, 5'd0, OPC_JALR);
            end else
              instr32 = enc_r(7'b000_0000, rs2, 5'd0, 3'b000, rd);       // C.MV
          end else begin
            if (rs2 == 5'd0) begin
              if (rd == 5'd0) instr32 = EBREAK;                          // C.EBREAK
              else instr32 = enc_i(12'h0, rd, 3'b000, 5'd1, OPC_JALR);   // C.JALR
            end else
              instr32 = enc_r(7'b000_0000, rs2, rd, 3'b000, rd);         // C.ADD
          end
        end
        3'b110: instr32 = enc_s(uimm_swsp, rs2, 5'd2, 3'b010);           // C.SWSP
        default: illegal = 1'b1;   // C.FLDSP C.FLWSP C.FSDSP C.FSWSP
      endcase

      default: begin              // not compressed: pass through
        instr32 = 32'h0;
        illegal = 1'b0;
      end
    endcase
  end

endmodule

`default_nettype wire
