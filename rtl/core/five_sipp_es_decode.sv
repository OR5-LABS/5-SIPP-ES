// ============================================================================
// five_sipp_es_decode.sv — Combinational instruction decoder for RV32IMAC_Zicsr_Zifencei_Zbb
// Covers: RV32I, RV32M, RV32A, Zbb, DOT8, FENCE (NOP), FENCE.I,
//         SYSTEM (CSR/ECALL/EBREAK/MRET/SRET/WFI/SFENCE.VMA)
// 16-bit (RV32C) instructions are expanded to their 32-bit form in the IF
// stage (five_sipp_es_compress.sv) before they reach this decoder.
// ============================================================================

`default_nettype none

module five_sipp_es_decode
  import five_sipp_es_pkg::*;
(
  input  wire logic [31:0] instr,
  input  wire priv_t       priv,

  output logic [4:0]  rs1,
  output logic [4:0]  rs2,
  output logic [4:0]  rd,
  output logic [31:0] imm,
  output ctrl_t       ctrl,
  output logic [11:0] csr_addr,
  output logic [2:0]  funct3,
  output logic [6:0]  funct7,
  output logic [4:0]  amo_op
);

  logic [6:0] opcode;
  assign opcode   = instr[6:0];
  assign funct3   = instr[14:12];
  assign funct7   = instr[31:25];
  assign rs1      = instr[19:15];
  assign rs2      = instr[24:20];
  assign rd       = instr[11:7];
  assign csr_addr = instr[31:20];
  assign amo_op   = instr[31:27];

  logic [31:0] imm_i, imm_s, imm_b, imm_u, imm_j;
  assign imm_i = {{20{instr[31]}}, instr[31:20]};
  assign imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
  assign imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
  assign imm_u = {instr[31:12], 12'h0};
  assign imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

  always_comb begin
    imm         = 32'h0;
    ctrl        = '0;
    ctrl.wb_sel = WB_NONE;
    ctrl.alu_op = ALU_ADD;

    case (opcode)

      OP_LUI: begin
        imm            = imm_u;
        ctrl.reg_write = 1'b1;
        ctrl.wb_sel    = WB_ALU;
        ctrl.use_imm   = 1'b1;
        ctrl.alu_op    = ALU_COPY_B;
      end

      OP_AUIPC: begin
        imm            = imm_u;
        ctrl.reg_write = 1'b1;
        ctrl.wb_sel    = WB_ALU;
        ctrl.use_imm   = 1'b1;
        ctrl.is_auipc  = 1'b1;
        ctrl.alu_op    = ALU_ADD;
      end

      OP_JAL: begin
        imm            = imm_j;
        ctrl.reg_write = 1'b1;
        ctrl.wb_sel    = WB_PC4;
        ctrl.is_jal    = 1'b1;
        ctrl.use_imm   = 1'b1;
        ctrl.alu_op    = ALU_ADD;
      end

      OP_JALR: begin
        if (funct3 == 3'b000) begin
          imm            = imm_i;
          ctrl.reg_write = 1'b1;
          ctrl.wb_sel    = WB_PC4;
          ctrl.is_jalr   = 1'b1;
          ctrl.use_imm   = 1'b1;
          ctrl.alu_op    = ALU_ADD;
        end else ctrl.is_illegal = 1'b1;
      end

      OP_BRANCH: begin
        imm            = imm_b;
        ctrl.is_branch = 1'b1;
        case (funct3)
          3'b000:  ctrl.alu_op = ALU_SUB;
          3'b001:  ctrl.alu_op = ALU_SUB;
          3'b100:  ctrl.alu_op = ALU_SLT;
          3'b101:  ctrl.alu_op = ALU_SLT;
          3'b110:  ctrl.alu_op = ALU_SLTU;
          3'b111:  ctrl.alu_op = ALU_SLTU;
          default: ctrl.is_illegal = 1'b1;
        endcase
      end

      OP_LOAD: begin
        imm             = imm_i;
        ctrl.reg_write  = 1'b1;
        ctrl.wb_sel     = WB_MEM;
        ctrl.mem_read   = 1'b1;
        ctrl.is_load    = 1'b1;
        ctrl.use_imm    = 1'b1;
        ctrl.alu_op     = ALU_ADD;
        case (funct3)
          3'b000: begin ctrl.mem_width = MW_BYTE; ctrl.mem_signed = 1'b1; end
          3'b001: begin ctrl.mem_width = MW_HALF; ctrl.mem_signed = 1'b1; end
          3'b010: begin ctrl.mem_width = MW_WORD; ctrl.mem_signed = 1'b0; end
          3'b100: begin ctrl.mem_width = MW_BYTE; ctrl.mem_signed = 1'b0; end
          3'b101: begin ctrl.mem_width = MW_HALF; ctrl.mem_signed = 1'b0; end
          default: begin
            ctrl.is_illegal = 1'b1;
            ctrl.mem_read   = 1'b0;
            ctrl.is_load    = 1'b0;
            ctrl.reg_write  = 1'b0;
          end
        endcase
      end

      OP_STORE: begin
        imm            = imm_s;
        ctrl.mem_write = 1'b1;
        ctrl.use_imm   = 1'b1;
        ctrl.alu_op    = ALU_ADD;
        case (funct3)
          3'b000: ctrl.mem_width = MW_BYTE;
          3'b001: ctrl.mem_width = MW_HALF;
          3'b010: ctrl.mem_width = MW_WORD;
          default: begin
            ctrl.is_illegal = 1'b1;
            ctrl.mem_write  = 1'b0;
          end
        endcase
      end

      OP_IMM: begin
        imm            = imm_i;
        ctrl.reg_write = 1'b1;
        ctrl.wb_sel    = WB_ALU;
        ctrl.use_imm   = 1'b1;
        case (funct3)
          3'b000: ctrl.alu_op = ALU_ADD;
          3'b010: ctrl.alu_op = ALU_SLT;
          3'b011: ctrl.alu_op = ALU_SLTU;
          3'b100: ctrl.alu_op = ALU_XOR;
          3'b110: ctrl.alu_op = ALU_OR;
          3'b111: ctrl.alu_op = ALU_AND;
          3'b001: begin
            if (funct7 == 7'b000_0000) ctrl.alu_op = ALU_SLL;
            // Zbb single-operand ops share funct3=001 / funct7=0110000 and
            // are selected by the rs2 field.
            else if (funct7 == 7'b011_0000) begin
              case (instr[24:20])
                5'b00000: ctrl.alu_op = ALU_CLZ;
                5'b00001: ctrl.alu_op = ALU_CTZ;
                5'b00010: ctrl.alu_op = ALU_CPOP;
                5'b00100: ctrl.alu_op = ALU_SEXT_B;
                5'b00101: ctrl.alu_op = ALU_SEXT_H;
                default:  ctrl.is_illegal = 1'b1;
              endcase
            end
            else                       ctrl.is_illegal = 1'b1;
          end
          3'b101: begin
            if      (funct7 == 7'b000_0000) ctrl.alu_op = ALU_SRL;
            else if (funct7 == 7'b010_0000) ctrl.alu_op = ALU_SRA;
            else if (funct7 == 7'b011_0000) ctrl.alu_op = ALU_ROR;  // Zbb RORI
            else if (instr[31:20] == 12'b0010100_00111) ctrl.alu_op = ALU_ORC_B;
            else if (instr[31:20] == 12'b0110100_11000) ctrl.alu_op = ALU_REV8;
            else                            ctrl.is_illegal = 1'b1;
          end
          default: ctrl.is_illegal = 1'b1;
        endcase
        if (ctrl.is_illegal) begin
          ctrl.reg_write = 1'b0;
          ctrl.wb_sel    = WB_NONE;
        end
      end

      OP_REG: begin
        ctrl.reg_write = 1'b1;
        ctrl.wb_sel    = WB_ALU;
        if (funct7 == 7'b000_0001) begin
          case (funct3)
            3'b000: ctrl.alu_op = ALU_MUL;
            3'b001: ctrl.alu_op = ALU_MULH;
            3'b010: ctrl.alu_op = ALU_MULHSU;
            3'b011: ctrl.alu_op = ALU_MULHU;
            3'b100: ctrl.alu_op = ALU_DIV;
            3'b101: ctrl.alu_op = ALU_DIVU;
            3'b110: ctrl.alu_op = ALU_REM;
            3'b111: ctrl.alu_op = ALU_REMU;
            default: begin
              ctrl.is_illegal = 1'b1;
              ctrl.reg_write  = 1'b0;
              ctrl.wb_sel     = WB_NONE;
            end
          endcase
        end else if (funct7 == 7'b000_0100 && funct3 == 3'b100) begin
          // Zbb ZEXT.H (RV32 encoding): pack rd, rs1, x0
          if (instr[24:20] == 5'b00000) ctrl.alu_op = ALU_ZEXT_H;
          else begin
            ctrl.is_illegal = 1'b1;
            ctrl.reg_write  = 1'b0;
            ctrl.wb_sel     = WB_NONE;
          end
        end else begin
          case ({funct7, funct3})
            {7'b000_0000, 3'b000}: ctrl.alu_op = ALU_ADD;
            {7'b010_0000, 3'b000}: ctrl.alu_op = ALU_SUB;
            {7'b000_0000, 3'b001}: ctrl.alu_op = ALU_SLL;
            {7'b000_0000, 3'b010}: ctrl.alu_op = ALU_SLT;
            {7'b000_0000, 3'b011}: ctrl.alu_op = ALU_SLTU;
            {7'b000_0000, 3'b100}: ctrl.alu_op = ALU_XOR;
            {7'b000_0000, 3'b101}: ctrl.alu_op = ALU_SRL;
            {7'b010_0000, 3'b101}: ctrl.alu_op = ALU_SRA;
            {7'b000_0000, 3'b110}: ctrl.alu_op = ALU_OR;
            {7'b000_0000, 3'b111}: ctrl.alu_op = ALU_AND;
            // ---- Zbb ----
            {7'b010_0000, 3'b111}: ctrl.alu_op = ALU_ANDN;
            {7'b010_0000, 3'b110}: ctrl.alu_op = ALU_ORN;
            {7'b010_0000, 3'b100}: ctrl.alu_op = ALU_XNOR;
            {7'b000_0101, 3'b100}: ctrl.alu_op = ALU_MIN;
            {7'b000_0101, 3'b101}: ctrl.alu_op = ALU_MINU;
            {7'b000_0101, 3'b110}: ctrl.alu_op = ALU_MAX;
            {7'b000_0101, 3'b111}: ctrl.alu_op = ALU_MAXU;
            {7'b011_0000, 3'b001}: ctrl.alu_op = ALU_ROL;
            {7'b011_0000, 3'b101}: ctrl.alu_op = ALU_ROR;
            default: begin
              ctrl.is_illegal = 1'b1;
              ctrl.reg_write  = 1'b0;
              ctrl.wb_sel     = WB_NONE;
            end
          endcase
        end
      end

      OP_MISC_MEM: begin
        ctrl.alu_op = ALU_ADD;
        ctrl.wb_sel = WB_NONE;
        // FENCE and FENCE.I, whatever their other fields hold. The other codes are reserved or belong
        // to extensions this core does not have (cache-block operations).
        if (funct3[2:1] != 2'b00) ctrl.is_illegal = 1'b1;
      end

      OP_SYSTEM: begin
        case (funct3)
          CSR_RW, CSR_RS, CSR_RC, CSR_RWI, CSR_RSI, CSR_RCI: begin
            ctrl.is_csr    = 1'b1;
            ctrl.reg_write = 1'b1;
            ctrl.wb_sel    = WB_CSR;
            ctrl.alu_op    = ALU_ADD;
          end
          3'b000: begin
            ctrl.is_system = 1'b1;
            ctrl.alu_op    = ALU_ADD;
            case (instr[31:20])
              12'h000: ;                           // ECALL
              12'h001: ;                           // EBREAK
              12'h302: if (priv != PRIV_M)         // MRET: M-mode only
                         ctrl.is_illegal = 1'b1;
              12'h102: if (priv == PRIV_U)         // SRET: S or M only
                         ctrl.is_illegal = 1'b1;
              // WFI parks the core until an interrupt is pending. With S-mode present it may not
              // wait without a bound in U-mode, so it is illegal there whatever mstatus.TW says.
              12'h105: if (priv == PRIV_U)
                         ctrl.is_illegal = 1'b1;
              default: begin
                // SFENCE.VMA: opcode field is 12'h120 + rs2/rs1; treat as NOP if M/S
                if (instr[31:25] == 7'b000_1001 && priv != PRIV_U) begin
                  // sfence.vma — implement as NOP
                end else begin
                  ctrl.is_illegal = 1'b1;
                end
              end
            endcase
            // rd must be x0; rs1 too, except for SFENCE.VMA (its rs1/rs2 are operands)
            if (rd != 5'd0 || (rs1 != 5'd0 && instr[31:25] != 7'b000_1001))
              ctrl.is_illegal = 1'b1;
          end
          default: ctrl.is_illegal = 1'b1;
        endcase
      end

      // ======================================================================
      // CUSTOM-0 — vendor-defined extension
      //   DOT8 rd, rs1, rs2   (funct7=0000000, funct3=000): AI int8x4 dot product
      // ======================================================================
      OP_CUSTOM0: begin
        if (funct7 == 7'b000_0000 && funct3 == 3'b000) begin
          // DOT8 — uses standard R-type encoding
          ctrl.reg_write = 1'b1;
          ctrl.wb_sel    = WB_ALU;
          ctrl.alu_op    = ALU_DOT8;
        end else begin
          ctrl.is_illegal = 1'b1;
        end
      end

      OP_AMO: begin
        if (funct3 == 3'b010) begin
          ctrl.is_amo    = 1'b1;
          ctrl.alu_op    = ALU_ADD;
          ctrl.use_imm   = 1'b1;       // address = rs1 + 0 (imm stays 0)
          ctrl.mem_width = MW_WORD;
          case (amo_op)
            5'b00010: if (rs2 != 5'd0) begin   // LR.W requires rs2 = x0
              ctrl.is_illegal = 1'b1;
              ctrl.is_amo     = 1'b0;
            end else begin // LR.W
              ctrl.mem_read  = 1'b1;
              ctrl.is_load   = 1'b1;
              ctrl.reg_write = 1'b1;
              ctrl.wb_sel    = WB_MEM;
            end
            5'b00011: begin // SC.W: conditional store; rd (0/1) produced in MEM
              ctrl.mem_write = 1'b1;
              ctrl.is_load   = 1'b1;   // result comes from MEM -> load-use stall
              ctrl.reg_write = 1'b1;
              ctrl.wb_sel    = WB_MEM;
            end
            5'b00001, 5'b00000, 5'b00100, 5'b01100, 5'b01000,
            5'b10000, 5'b10100, 5'b11000, 5'b11100: begin
              // AMO read-modify-write, sequenced in the MEM stage
              ctrl.mem_read  = 1'b1;
              ctrl.mem_write = 1'b1;
              ctrl.is_load   = 1'b1;   // rd = old memory value -> load-use stall
              ctrl.reg_write = 1'b1;
              ctrl.wb_sel    = WB_MEM;
            end
            default: begin
              ctrl.is_illegal = 1'b1;
              ctrl.is_amo     = 1'b0;
            end
          endcase
        end else ctrl.is_illegal = 1'b1;
      end

      default: ctrl.is_illegal = 1'b1;
    endcase
  end

endmodule

`default_nettype wire
