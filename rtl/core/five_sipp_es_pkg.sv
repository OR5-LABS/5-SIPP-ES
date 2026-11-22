// ============================================================================
// five_sipp_es_pkg.sv — Shared types and constants for the 5-SIPP-ES core
// ISA   : RV32IMAC_Zicsr_Zbb_Zcb
// Privi : M + S + U
// Extras: PMP (8 entries), trap delegation, HPM counters
// ============================================================================

package five_sipp_es_pkg;

  // --------------------------------------------------------------------------
  // ISA parameters
  // --------------------------------------------------------------------------
  parameter XLEN     = 32;
  parameter REG_N    = 32;
  parameter PMP_N    = 8;       // number of PMP entries

  // --------------------------------------------------------------------------
  // Opcode constants (bits [6:0])
  // --------------------------------------------------------------------------
  parameter OP_LOAD     = 7'h03;
  parameter OP_MISC_MEM = 7'h0F;
  parameter OP_IMM      = 7'h13;
  parameter OP_AUIPC    = 7'h17;
  parameter OP_STORE    = 7'h23;
  parameter OP_AMO      = 7'h2F;
  parameter OP_REG      = 7'h33;
  parameter OP_LUI      = 7'h37;
  parameter OP_BRANCH   = 7'h63;
  parameter OP_JALR     = 7'h67;
  parameter OP_JAL      = 7'h6F;
  parameter OP_SYSTEM   = 7'h73;

  // --------------------------------------------------------------------------
  // ALU operations
  //   ALU_DOT8 — AI-native int8x4 signed dot product (a · b)
  //             rd = sext(a[7:0])*sext(b[7:0]) + sext(a[15:8])*sext(b[15:8])
  //                + sext(a[23:16])*sext(b[23:16]) + sext(a[31:24])*sext(b[31:24])
  // --------------------------------------------------------------------------
  typedef enum logic [5:0] {
    ALU_ADD,     ALU_SUB,    ALU_SLL,    ALU_SLT,    ALU_SLTU,
    ALU_XOR,     ALU_SRL,    ALU_SRA,    ALU_OR,     ALU_AND,
    ALU_MUL,     ALU_MULH,   ALU_MULHSU, ALU_MULHU,
    ALU_DIV,     ALU_DIVU,   ALU_REM,    ALU_REMU,
    ALU_COPY_B,
    ALU_DOT8,
    // ---- Zbb (bit manipulation, base subset) ----
    ALU_ANDN,    ALU_ORN,    ALU_XNOR,
    ALU_CLZ,     ALU_CTZ,    ALU_CPOP,
    ALU_MAX,     ALU_MAXU,   ALU_MIN,    ALU_MINU,
    ALU_SEXT_B,  ALU_SEXT_H, ALU_ZEXT_H,
    ALU_ROL,     ALU_ROR,
    ALU_ORC_B,   ALU_REV8
  } alu_op_t;

  // --------------------------------------------------------------------------
  // Custom opcodes — RISC-V reserves these for vendor-defined instructions
  // --------------------------------------------------------------------------
  parameter OP_CUSTOM0  = 7'h0B;  // AI / PQC custom ops (DOT8 etc)

  // --------------------------------------------------------------------------
  // Writeback select
  // --------------------------------------------------------------------------
  typedef enum logic [2:0] {
    WB_ALU,   WB_MEM,   WB_PC4,   WB_CSR,   WB_NONE
  } wb_sel_t;

  // --------------------------------------------------------------------------
  // Memory access width
  // --------------------------------------------------------------------------
  typedef enum logic [1:0] {
    MW_BYTE,  MW_HALF,  MW_WORD
  } mem_width_t;

  // --------------------------------------------------------------------------
  // Privilege levels (RISC-V encoding)
  // --------------------------------------------------------------------------
  typedef enum logic [1:0] {
    PRIV_U = 2'b00,
    PRIV_S = 2'b01,
    PRIV_M = 2'b11
  } priv_t;

  // --------------------------------------------------------------------------
  // Pipeline control bundle
  // --------------------------------------------------------------------------
  typedef struct packed {
    logic        reg_write;
    wb_sel_t     wb_sel;
    logic        mem_read;
    logic        mem_write;
    logic        mem_signed;
    mem_width_t  mem_width;
    logic        is_branch;
    logic        is_jal;
    logic        is_jalr;
    logic        is_auipc;
    logic        use_imm;
    logic        is_csr;
    logic        is_system;
    logic        is_amo;
    logic        is_load;
    logic        is_illegal;
    alu_op_t     alu_op;
  } ctrl_t;

  // --------------------------------------------------------------------------
  // CSR opcodes (funct3 field of SYSTEM)
  // --------------------------------------------------------------------------
  parameter CSR_RW  = 3'h1;
  parameter CSR_RS  = 3'h2;
  parameter CSR_RC  = 3'h3;
  parameter CSR_RWI = 3'h5;
  parameter CSR_RSI = 3'h6;
  parameter CSR_RCI = 3'h7;

  // --------------------------------------------------------------------------
  // Exception / interrupt causes
  // --------------------------------------------------------------------------
  parameter CAUSE_INST_ALIGN  = 32'h0000_0000;
  parameter CAUSE_INST_FAULT  = 32'h0000_0001;
  parameter CAUSE_ILLEGAL     = 32'h0000_0002;
  parameter CAUSE_BREAKPOINT  = 32'h0000_0003;
  parameter CAUSE_LOAD_ALIGN  = 32'h0000_0004;
  parameter CAUSE_LOAD_FAULT  = 32'h0000_0005;
  parameter CAUSE_STORE_ALIGN = 32'h0000_0006;
  parameter CAUSE_STORE_FAULT = 32'h0000_0007;
  parameter CAUSE_ECALL_U     = 32'h0000_0008;
  parameter CAUSE_ECALL_S     = 32'h0000_0009;
  parameter CAUSE_ECALL_M     = 32'h0000_000B;
  // Interrupt causes (bit 31 set)
  parameter CAUSE_INT_SSW     = 32'h8000_0001;
  parameter CAUSE_INT_MSW     = 32'h8000_0003;
  parameter CAUSE_INT_STIMER  = 32'h8000_0005;
  parameter CAUSE_INT_MTIMER  = 32'h8000_0007;
  parameter CAUSE_INT_SEXT    = 32'h8000_0009;
  parameter CAUSE_INT_MEXT    = 32'h8000_000B;

  // --------------------------------------------------------------------------
  // PMP address-matching modes (cfg bits [4:3])
  // --------------------------------------------------------------------------
  parameter PMP_OFF   = 2'b00;
  parameter PMP_TOR   = 2'b01;
  parameter PMP_NA4   = 2'b10;
  parameter PMP_NAPOT = 2'b11;

  // --------------------------------------------------------------------------
  // PMP access types
  // --------------------------------------------------------------------------
  typedef enum logic [1:0] {
    PMP_ACC_R,  PMP_ACC_W,  PMP_ACC_X
  } pmp_access_t;

endpackage
