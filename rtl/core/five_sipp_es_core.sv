// ============================================================================
// five_sipp_es_core.sv -- 5-SIPP-ES RV32IMAC_Zicsr_Zifencei_Zbb_Zcb, 5-stage in-order
//                       pipeline (IF -> ID -> EX -> MEM -> WB), M/S/U modes.
//
// Memory interface: SYNCHRONOUS READ (block RAM, SRAM macro, AHB-style)
//   imem_addr is the address of the NEXT fetch; imem_rdata returns it one clock
//   later.  dmem_* is driven from EX (address phase); dmem_rdata/dmem_valid belong
//   to the access that is in MEM (data phase).  dmem_valid=0 extends the data phase.
//   Every path has a full clock period; nothing uses the falling edge.
//
// Where things happen
//   IF  : next-fetch address from registers plus two "compressed?" bit pairs;
//         BTB / direction counters / return stack steer the fetch; RVC expansion
//   ID  : decode, register read, PMP lookup of the fetch address, forwarding
//         selects, redirect for JAL / returns / taken branches the BTB missed
//   EX  : ALU, branch resolution, CSRs, load/store address phase, ALL traps
//   MEM : load data alignment, multiplier sum, bit counts, second and third AMO beats
//   A misprediction, trap or xRET is applied from a register (rdr_q) one cycle after
//   it leaves EX: three bubbles.  ex_v squashes what entered EX in between.
//
// PMP: fetches are always checked.  Loads/stores take two extra EX cycles while the
//   PMP can restrict them (S/U-mode, MPRV, or a locked entry): the lookup starts from
//   a registered address and its result is registered; plain M-mode code pays nothing.
// Misaligned loads/stores raise an address-misaligned exception.
// ============================================================================

`default_nettype none

module five_sipp_es_core
  import five_sipp_es_pkg::*;
#(
  parameter              RESET_ADDR = 32'h0000_0000,
  parameter int unsigned BHT_BITS   = 9,    // 2-bit direction counters: 2^BHT_BITS
  parameter int unsigned GHR_BITS   = 4,    // global branch history folded into the BHT index
  parameter int unsigned BTB_BITS   = 7     // direct-mapped target buffer: 2^BTB_BITS
)(
  input  wire logic        clk, rst,
  // Instruction memory (synchronous read)
  output logic [31:0] imem_addr,
  input  wire logic [31:0] imem_rdata,
  // Data memory: address phase ...
  output logic [31:0] dmem_addr,
  output logic [31:0] dmem_wdata,
  output logic [3:0]  dmem_be,
  output logic        dmem_we,
  output logic        dmem_re,
  // ... and data phase, one or more clocks later
  input  wire logic [31:0] dmem_rdata,
  input  wire logic        dmem_valid,
  // Interrupts
  input  wire logic        mtip, msip, meip, seip,
  // ----- CLIC (Core-Local Interrupt Controller) -----
  input  wire logic        clic_irq,       // level-gated interrupt offered by CLIC
  input  wire logic [3:0]  clic_id,        // its id
  input  wire logic [7:0]  clic_level,     // its level
  output logic [7:0]  clic_mil,       // core's current running interrupt level
  output logic [31:0] clic_mtvt,      // vector-table base (mtvt), exported for wiring
  output logic        clic_claim,     // one-cycle accept pulse
  output logic [3:0]  clic_claim_id,  // accepted id
  // Retirement trace (one instruction per cycle; trapping instructions do not retire)
  output logic        retire_valid,
  output logic [31:0] retire_pc,
  output logic [31:0] retire_instr,   // 16-bit instructions zero-extended
  output logic        retire_rd_we,
  output logic [4:0]  retire_rd,
  output logic [31:0] retire_rd_val,
  // Debug
  output logic        halted
);
  localparam logic [31:0] NOP_INSTR = 32'h0000_0013;

  // =========================================================================
  // Pipeline registers and control
  // =========================================================================
  // IF/ID
  logic [31:0] ifid_pc, ifid_instr, ifid_raw, ifid_pred_tgt;
  logic [31:2] ifid_w2;                 // word address of the second half (spanning instr.)
  logic        ifid_valid, ifid_rvc, ifid_span, ifid_pred;
  logic [1:0]  ifid_ctr;
  logic [GHR_BITS-1:0] ghist, ifid_ghist, idex_ghist;   // branch history and its fetch-time copies
  // ID/EX
  logic [31:0] idex_pc, idex_instr, idex_raw, idex_imm, idex_rs1_data, idex_rs2_data;
  logic [31:0] idex_br_target, idex_seq_pc, idex_pred_tgt;
  logic [4:0]  idex_rs1, idex_rs2, idex_rd;
  ctrl_t       idex_ctrl;
  logic [11:0] idex_csr_addr;
  logic [2:0]  idex_funct3;
  logic        idex_valid, idex_pred, idex_is_mul, idex_is_div;
  logic [1:0]  idex_ctr, idex_fsel1, idex_fsel2;
  logic        idex_ff1, idex_ff2;      // PMP denies the first / second fetched word
  // EX/MEM
  logic [31:0] exmem_pc, exmem_raw, exmem_result, exmem_store_data;
  logic [4:0]  exmem_rd, exmem_amo_op;
  logic        exmem_valid, exmem_reg_write, exmem_bus, exmem_load, exmem_signed;
  logic        exmem_is_rmw, exmem_is_sc, exmem_sc_ok, exmem_is_mul;
  mem_width_t  exmem_width;
  logic [1:0]  exmem_mul_sel;           // 0 low word, 1 high word, 2 DOT8, 3 bit count
  logic        exmem_cpop;
  // MEM/WB
  logic [31:0] memwb_pc, memwb_raw, memwb_result;
  logic [4:0]  memwb_rd;
  logic        memwb_valid, memwb_reg_write;

  // Registered redirect
  logic        rdr_q;
  logic [31:0] rdr_tgt_q;
  logic        ex_redirect;
  logic [31:0] ex_target;

  // Stalls
  logic        load_use, mem_stall, div_stall, wfi_stall, pmp_stall;
  wire         ex_freeze = mem_stall | div_stall | wfi_stall | pmp_stall;
  wire         fe_stall  = load_use | ex_freeze;

  // CLIC vector-fetch state machine
  typedef enum logic [1:0] { VF_IDLE, VF_ADDR, VF_DATA } vf_e;
  vf_e         vf_state;
  wire         clic_busy = (vf_state != VF_IDLE);
  logic        clic_accept, clic_commit;

  // EX holds a right-path instruction that may act
  wire         ex_v = idex_valid && !rdr_q && !clic_busy;

  logic [31:0] ex_fwd_rs1, ex_fwd_rs2;

  // =========================================================================
  // IF stage
  // =========================================================================
  // Tables are indexed by word address, with pc[1] folded into the top index bit: code
  // made of 32-bit instructions uses every entry, and two 16-bit instructions in one
  // word still get different ones.  pc[1] is part of the tag.
  localparam int unsigned BTB_TAGW = 31 - BTB_BITS;
  function automatic logic [BTB_BITS-1:0] btb_idx(input logic [31:0] p);
    btb_idx = p[BTB_BITS+1:2] ^ {p[1], {(BTB_BITS-1){1'b0}}};
  endfunction
  function automatic logic [BTB_TAGW-1:0] btb_tagf(input logic [31:0] p);
    btb_tagf = {p[31:BTB_BITS+2], p[1]};
  endfunction
  function automatic logic [BHT_BITS-1:0] bht_idx(input logic [31:0] p, input logic [GHR_BITS-1:0] h);
    bht_idx = p[BHT_BITS:1] ^ BHT_BITS'(h);
  endfunction
  localparam logic [1:0]  BT_BRANCH = 2'd0, BT_JUMP = 2'd1, BT_RET = 2'd2;

  (* ram_style = "distributed" *) logic [1:0]          bht     [0:(1<<BHT_BITS)-1];
  (* ram_style = "distributed" *) logic [BTB_TAGW-1:0] btb_tag [0:(1<<BTB_BITS)-1];
  (* ram_style = "distributed" *) logic [31:1]         btb_tgt [0:(1<<BTB_BITS)-1];
  (* ram_style = "distributed" *) logic [1:0]          btb_typ [0:(1<<BTB_BITS)-1];
  logic [(1<<BTB_BITS)-1:0]                            btb_valid;

  logic [31:0] pc_if;                   // PC of the instruction on imem_rdata
  logic [31:2] faddr;                   // word address that produced imem_rdata
  logic        straddle;                // imem_rdata holds the second half
  logic [15:0] strad_lo;                // first half, saved earlier

  // Return address stack: updated by ID, read by IF and ID.  Not check-pointed: a
  // stale entry costs a misprediction, never correctness.
  logic [31:1] ras [0:7];
  logic [31:1] ras_top;
  logic [2:0]  ras_ptr;
  logic [3:0]  ras_cnt;
  logic        ras_valid;

  wire [1:0]  bht_rd   = bht[bht_idx(pc_if, ghist)];
  wire [1:0]  btb_rtyp = btb_typ[btb_idx(pc_if)];
  wire        btb_hit  = btb_valid[btb_idx(pc_if)] &&
                         (btb_tag[btb_idx(pc_if)] == btb_tagf(pc_if));
  wire        if_pred  = btb_hit && ((btb_rtyp == BT_JUMP) || (btb_rtyp == BT_RET && ras_valid) ||
                                     (btb_rtyp == BT_BRANCH && bht_rd[1]));
  wire [31:0] if_ptgt  = {(btb_rtyp == BT_RET) ? ras_top : btb_tgt[btb_idx(pc_if)], 1'b0};

  wire        lo_comp = (imem_rdata[1:0]   != 2'b11);
  wire        hi_comp = (imem_rdata[17:16] != 2'b11);
  // a 32-bit instruction starts in the upper half and its first half is not saved yet
  wire        need_straddle = pc_if[1] && !straddle && !hi_comp;
  wire        if_rvc  = !straddle && (pc_if[1] ? hi_comp : lo_comp);

  logic [31:0] if_c_instr32;
  logic        if_c_illegal, unused_is_c;
  wire  [15:0] if_half = pc_if[1] ? imem_rdata[31:16] : imem_rdata[15:0];
  five_sipp_es_compress u_rvc (
    .instr16 (if_half), .instr32 (if_c_instr32),
    .is_compressed (unused_is_c), .illegal (if_c_illegal));

  wire [31:0] if_full  = straddle ? {imem_rdata[15:0], strad_lo} : imem_rdata;
  wire [31:0] if_raw   = if_rvc ? {16'h0, if_half} : if_full;
  // an illegal 16-bit encoding becomes 32'h0, which the decoder rejects
  wire [31:0] if_instr = if_rvc ? (if_c_illegal ? 32'h0 : if_c_instr32) : if_full;

  // Sequential flow: when the next instruction starts in the upper half of the word
  // just read, it is either compressed (same word again) or its first half is saved
  // now and the following word is fetched, so straight-line code never loses a cycle.
  wire        next_in_hi = straddle || (!pc_if[1] && lo_comp);
  wire        seq_strad  = next_in_hi && !hi_comp;
  wire        seq_same   = next_in_hi &&  hi_comp;
  wire [31:2] faddr_p1   = faddr + 30'd1;
  wire [31:0] pc_p2      = pc_if + 32'd2;
  wire [31:0] pc_p4      = pc_if + 32'd4;

  logic        id_redir;
  logic [31:0] id_redir_tgt;

  logic [31:2] faddr_n;
  always_comb begin
    if      (rdr_q)                     faddr_n = rdr_tgt_q[31:2];
    else if (fe_stall)                  faddr_n = faddr;
    else if (id_redir)                  faddr_n = id_redir_tgt[31:2];
    else if (if_pred && !need_straddle) faddr_n = if_ptgt[31:2];
    else if (seq_same)                  faddr_n = faddr;
    else                                faddr_n = faddr_p1;
  end
  assign imem_addr = rst ? RESET_ADDR : {faddr_n, 2'b00};

  always_ff @(posedge clk) begin
    if (rst) begin
      pc_if <= RESET_ADDR; faddr <= RESET_ADDR[31:2]; straddle <= 1'b0; strad_lo <= 16'h0;
      ifid_valid <= 1'b0; ifid_pc <= 32'h0; ifid_instr <= NOP_INSTR; ifid_raw <= NOP_INSTR;
      ifid_rvc <= 1'b0; ifid_span <= 1'b0; ifid_w2 <= '0;
      ifid_pred <= 1'b0; ifid_pred_tgt <= 32'h0; ifid_ctr <= 2'b01; ifid_ghist <= '0;
    end else begin
      faddr <= faddr_n;
      if (rdr_q) begin
        pc_if <= rdr_tgt_q; straddle <= 1'b0; ifid_valid <= 1'b0;
      end else if (fe_stall) begin
        // hold
      end else if (id_redir) begin
        pc_if <= id_redir_tgt; straddle <= 1'b0; ifid_valid <= 1'b0;
      end else if (need_straddle) begin
        strad_lo <= imem_rdata[31:16]; straddle <= 1'b1; ifid_valid <= 1'b0;
      end else begin
        ifid_valid    <= 1'b1;
        ifid_pc       <= pc_if;
        ifid_instr    <= if_instr;
        ifid_raw      <= if_raw;
        ifid_rvc      <= if_rvc;
        ifid_span     <= straddle;
        ifid_w2       <= faddr;
        ifid_pred     <= if_pred;
        ifid_pred_tgt <= if_ptgt;
        ifid_ctr      <= bht_rd;
        ifid_ghist    <= ghist;
        straddle      <= seq_strad && !if_pred;
        strad_lo      <= imem_rdata[31:16];
        pc_if         <= if_pred ? if_ptgt : if_rvc ? pc_p2 : pc_p4;
      end
    end
  end

  // =========================================================================
  // ID stage
  // =========================================================================
  logic [4:0]  id_rs1, id_rs2, id_rd, id_amo_op;
  logic [31:0] id_imm, id_rs1_data, id_rs2_data;
  ctrl_t       id_ctrl;
  logic [11:0] id_csr_addr;
  logic [2:0]  id_funct3;
  logic [6:0]  id_funct7;
  priv_t       csr_priv, data_priv;

  wire         wb_reg_we = memwb_valid && memwb_reg_write && (memwb_rd != 5'd0);
  wire [4:0]   wb_rd     = memwb_rd;
  wire [31:0]  wb_wdata  = memwb_result;

  five_sipp_es_decode u_decode (
    .instr (ifid_instr), .priv (csr_priv),
    .rs1 (id_rs1), .rs2 (id_rs2), .rd (id_rd), .imm (id_imm), .ctrl (id_ctrl),
    .csr_addr (id_csr_addr), .funct3 (id_funct3), .funct7 (id_funct7), .amo_op (id_amo_op));

  five_sipp_es_regfile u_regfile (
    .clk (clk), .we (wb_reg_we), .rs1 (id_rs1), .rs2 (id_rs2), .rd (wb_rd),
    .wdata (wb_wdata), .rs1_data (id_rs1_data), .rs2_data (id_rs2_data));

  wire [6:0] id_opc    = ifid_instr[6:0];
  wire       id_use1   = !(id_opc == OP_LUI || id_opc == OP_AUIPC || id_opc == OP_JAL);
  wire       id_use2   = (id_opc == OP_BRANCH || id_opc == OP_STORE || id_opc == OP_REG ||
                          id_opc == OP_AMO || id_opc == OP_CUSTOM0);
  // finished in MEM: multiplies, DOT8 and bit counts
  wire       id_is_mul = id_ctrl.alu_op inside {ALU_MUL, ALU_MULH, ALU_MULHSU, ALU_MULHU, ALU_DOT8,
                                                ALU_CLZ, ALU_CTZ, ALU_CPOP};
  wire       id_is_div = id_ctrl.alu_op inside {ALU_DIV, ALU_DIVU, ALU_REM, ALU_REMU};

  // Results produced in MEM (loads, LR/SC/AMO, multiplies) can be forwarded from
  // MEM/WB only: a direct consumer waits one cycle in ID.
  assign load_use = idex_valid && (idex_ctrl.is_load || idex_is_mul) && (idex_rd != 5'd0) &&
                    ifid_valid && (((idex_rd == id_rs1) && id_use1) ||
                                   ((idex_rd == id_rs2) && id_use2));

  // Forwarding selects, decided here so that EX starts from a registered mux:
  // 01 = producer is in EX now, 10 = producer is in MEM now.
  function automatic logic [1:0] fwd_sel(input logic [4:0] r);
    if      (idex_valid  && idex_ctrl.reg_write && (idex_rd  != 5'd0) && (idex_rd  == r)) fwd_sel = 2'b01;
    else if (exmem_valid && exmem_reg_write     && (exmem_rd != 5'd0) && (exmem_rd == r)) fwd_sel = 2'b10;
    else                                                                                  fwd_sel = 2'b00;
  endfunction

  // ---- control flow the BTB did not know ------------------------------------
  wire [31:0] id_br_target = ifid_pc + id_imm;                 // JAL / Bxx
  wire [31:0] id_seq_pc    = ifid_pc + (ifid_rvc ? 32'd2 : 32'd4);
  wire        id_rd_link   = (id_rd  == 5'd1) || (id_rd  == 5'd5);
  wire        id_rs1_link  = (id_rs1 == 5'd1) || (id_rs1 == 5'd5);
  wire        id_is_ret    = id_ctrl.is_jalr && id_rs1_link && !id_rd_link;
  wire        id_is_call   = (id_ctrl.is_jal || id_ctrl.is_jalr) && id_rd_link;
  wire        id_go        = ifid_valid && !rdr_q && !fe_stall;
  assign id_redir     = id_go && !ifid_pred &&
                        (id_ctrl.is_jal || (id_ctrl.is_branch && !id_ctrl.is_illegal && ifid_ctr[1]) ||
                         (id_is_ret && ras_valid));
  assign id_redir_tgt = id_ctrl.is_jalr ? {ras_top, 1'b0} : id_br_target;

  wire [2:0] ras_ptr_m2 = ras_ptr - 3'd2;
  always_ff @(posedge clk) begin
    if (rst) begin
      ras_ptr <= 3'd0; ras_cnt <= 4'd0; ras_valid <= 1'b0; ras_top <= '0;
    end else if (id_go) begin
      if (id_is_call) begin
        ras[ras_ptr] <= id_seq_pc[31:1];
        ras_top      <= id_seq_pc[31:1];
        ras_ptr      <= ras_ptr + 3'd1;
        ras_valid    <= 1'b1;
        if (ras_cnt != 4'd8) ras_cnt <= ras_cnt + 4'd1;
      end else if (id_is_ret && ras_valid) begin
        ras_top   <= ras[ras_ptr_m2];
        ras_ptr   <= ras_ptr - 3'd1;
        ras_cnt   <= ras_cnt - 4'd1;
        ras_valid <= (ras_cnt > 4'd1);
      end
    end
  end

  // ---- PMP lookup of the fetched word(s) ------------------------------------
  // A 32-bit instruction on a halfword boundary touches two words; both must be
  // executable.  A write to a PMP CSR refetches what follows it (see EX).
  logic [PMP_N-1:0][7:0]  pmpcfg_pk;
  logic [PMP_N-1:0][31:0] pmpaddr_pk;
  logic id_x1, id_x2;
  five_sipp_es_pmp u_pmp_if1 (.pmpcfg (pmpcfg_pk), .pmpaddr (pmpaddr_pk), .addr (ifid_pc[31:2]),
    .priv (csr_priv), .allow_r (), .allow_w (), .allow_x (id_x1));
  five_sipp_es_pmp u_pmp_if2 (.pmpcfg (pmpcfg_pk), .pmpaddr (pmpaddr_pk), .addr (ifid_w2),
    .priv (csr_priv), .allow_r (), .allow_w (), .allow_x (id_x2));

  // =========================================================================
  // ID/EX register
  // =========================================================================
  always_ff @(posedge clk) begin
    if (rst) begin
      idex_valid <= 1'b0; idex_ctrl <= '0; idex_pc <= 32'h0; idex_instr <= NOP_INSTR;
      idex_rd <= 5'd0; idex_is_mul <= 1'b0; idex_is_div <= 1'b0; idex_pred <= 1'b0;
      idex_fsel1 <= 2'b00; idex_fsel2 <= 2'b00;
    end else if (rdr_q) begin
      idex_valid <= 1'b0;                      // wrong path
    end else if (ex_freeze) begin
      // The producers move on while EX waits: keep the operands being forwarded now.
      idex_rs1_data <= ex_fwd_rs1; idex_fsel1 <= 2'b00;
      idex_rs2_data <= ex_fwd_rs2; idex_fsel2 <= 2'b00;
    end else if (load_use || !ifid_valid) begin
      idex_valid <= 1'b0;
    end else begin
      idex_valid     <= 1'b1;
      idex_pc        <= ifid_pc;
      idex_instr     <= ifid_instr;
      idex_raw       <= ifid_raw;
      idex_imm       <= id_imm;
      idex_rs1_data  <= id_rs1_data;
      idex_rs2_data  <= id_rs2_data;
      idex_rs1       <= id_rs1;
      idex_rs2       <= id_rs2;
      idex_rd        <= id_rd;
      idex_ctrl      <= id_ctrl;
      idex_csr_addr  <= id_csr_addr;
      idex_funct3    <= id_funct3;
      idex_is_mul    <= id_is_mul && !id_ctrl.is_illegal;
      idex_is_div    <= id_is_div && !id_ctrl.is_illegal;
      idex_pred      <= ifid_pred | id_redir;
      idex_pred_tgt  <= id_redir ? id_redir_tgt : ifid_pred_tgt;
      idex_ctr       <= ifid_ctr;
      idex_ghist     <= ifid_ghist;
      idex_br_target <= id_br_target;
      idex_seq_pc    <= id_seq_pc;
      idex_fsel1     <= fwd_sel(id_rs1);
      idex_fsel2     <= fwd_sel(id_rs2);
      idex_ff1       <= !id_x1;
      idex_ff2       <= ifid_span && !id_x2;
    end
  end

  // =========================================================================
  // EX stage
  // =========================================================================
  assign ex_fwd_rs1 = idex_fsel1[0] ? exmem_result : idex_fsel1[1] ? memwb_result : idex_rs1_data;
  assign ex_fwd_rs2 = idex_fsel2[0] ? exmem_result : idex_fsel2[1] ? memwb_result : idex_rs2_data;

  wire [31:0] alu_a = idex_ctrl.is_auipc ? idex_pc  : ex_fwd_rs1;
  wire [31:0] alu_b = idex_ctrl.use_imm  ? idex_imm : ex_fwd_rs2;
  logic [31:0] alu_result;
  five_sipp_es_alu u_alu (.a(alu_a), .b(alu_b), .op(idex_ctrl.alu_op),
                          .result(alu_result));

  // rs1 + immediate: load/store address, AMO address (imm = 0) and JALR target
  wire [31:0] ls_addr     = ex_fwd_rs1 + idex_imm;
  wire [31:0] jalr_target = {ls_addr[31:1], 1'b0};

  logic branch_taken;
  always_comb begin
    case (idex_funct3)
      3'b000:  branch_taken = (ex_fwd_rs1 == ex_fwd_rs2);
      3'b001:  branch_taken = (ex_fwd_rs1 != ex_fwd_rs2);
      3'b100:  branch_taken = ($signed(ex_fwd_rs1) <  $signed(ex_fwd_rs2));
      3'b101:  branch_taken = ($signed(ex_fwd_rs1) >= $signed(ex_fwd_rs2));
      3'b110:  branch_taken = (ex_fwd_rs1 <  ex_fwd_rs2);
      3'b111:  branch_taken = (ex_fwd_rs1 >= ex_fwd_rs2);
      default: branch_taken = 1'b0;
    endcase
  end

  // ---- system instructions ---------------------------------------------------
  wire is_sys    = idex_ctrl.is_system && !idex_ctrl.is_illegal;
  wire is_ecall  = is_sys && (idex_instr[31:20] == 12'h000);
  wire is_ebreak = is_sys && (idex_instr[31:20] == 12'h001);
  wire is_mret   = is_sys && (idex_instr[31:20] == 12'h302);
  wire is_sret   = is_sys && (idex_instr[31:20] == 12'h102);
  wire is_wfi    = is_sys && (idex_instr[31:20] == 12'h105);
  wire is_sfence = is_sys && (idex_instr[31:25] == 7'b000_1001);
  wire is_fencei = (idex_instr[6:0] == OP_MISC_MEM) && (idex_instr[14:12] == 3'b001);

  // CSR access checks: csr[9:8] is the lowest privilege allowed, csr[11:10] == 11
  // marks it read-only; CSRRS/C(I) with rs1/uimm = 0 do not write.  A CSR that does
  // not exist is illegal too.
  logic [31:0] csr_rdata, csr_tvec, csr_epc, csr_int_cause;
  logic        csr_illegal, csr_int_pending, csr_wfi_wake, csr_tvm, csr_tsr, csr_tw, csr_mie;
  logic        pmp_active;
  wire         csr_writes = (idex_funct3[1:0] == 2'b01) || (idex_rs1 != 5'd0);
  wire         csr_fault  = idex_ctrl.is_csr &&
                            ((idex_csr_addr[9:8] > csr_priv) ||
                             ((idex_csr_addr[11:10] == 2'b11) && csr_writes) || csr_illegal);
  // mstatus.TVM / TSR / TW
  wire         virt_fault = ((csr_priv == PRIV_S) &&
                             ((csr_tvm && (is_sfence || (idex_ctrl.is_csr && idex_csr_addr == 12'h180))) ||
                              (csr_tsr && is_sret))) ||
                            ((csr_priv != PRIV_M) && csr_tw && is_wfi);
  wire         ex_illegal = idex_ctrl.is_illegal || csr_fault || virt_fault;

  wire ex_is_mem = idex_ctrl.mem_read || idex_ctrl.mem_write;
  wire ex_misal  = ex_is_mem && ((idex_ctrl.mem_width == MW_WORD && ls_addr[1:0] != 2'b00) ||
                                 (idex_ctrl.mem_width == MW_HALF && ls_addr[0]));

  // ---- traps -------------------------------------------------------------------
  // An interrupt is taken instead of the instruction in EX, which runs after the
  // handler returns.  A WFI with an interrupt pending completes first.
  wire         int_take = csr_int_pending && !(is_wfi && !ex_illegal && !idex_ff1 && !idex_ff2);
  logic        ex_trap0;                 // everything except a PMP denial of the access
  logic [31:0] trap_cause0, trap_tval0;
  always_comb begin
    ex_trap0    = 1'b1;
    trap_cause0 = 32'h0;
    trap_tval0  = 32'h0;
    if (int_take) begin
      trap_cause0 = csr_int_cause;
    end else if (idex_ff1 || idex_ff2) begin
      trap_cause0 = CAUSE_INST_FAULT;
      trap_tval0  = idex_ff1 ? idex_pc : {idex_pc[31:2] + 30'd1, 2'b00};
    end else if (ex_illegal) begin
      trap_cause0 = CAUSE_ILLEGAL;
      trap_tval0  = idex_raw;            // faulting bits (16-bit: zero-extended)
    end else if (is_ecall) begin
      trap_cause0 = (csr_priv == PRIV_U) ? CAUSE_ECALL_U :
                    (csr_priv == PRIV_S) ? CAUSE_ECALL_S : CAUSE_ECALL_M;
    end else if (is_ebreak) begin
      trap_cause0 = CAUSE_BREAKPOINT;
      trap_tval0  = idex_pc;
    end else if (ex_misal) begin         // an AMO reports store/AMO causes
      trap_cause0 = idex_ctrl.mem_write ? CAUSE_STORE_ALIGN : CAUSE_LOAD_ALIGN;
      trap_tval0  = ls_addr;
    end else begin
      ex_trap0 = 1'b0;
    end
  end

  // PMP lookup of a data access: only while it can deny one, from a registered address.
  // The stall conditions below ignore a trap taken in the same cycle: it flushes EX through
  // rdr_q anyway, and trap decisions stay out of the fetch-address path.
  logic        pmp_b1, pmp_b2;           // second EX cycle: lookup; third: its registered result
  logic [31:0] pmp_addr_q;
  logic        dp_r, dp_w, dp_r_q, dp_w_q;
  assign pmp_stall = ex_v && ex_is_mem && pmp_active && !pmp_b2 && !mem_stall;
  always_ff @(posedge clk) begin
    if (rst) begin pmp_b1 <= 1'b0; pmp_b2 <= 1'b0; end
    else begin
      pmp_b1 <= pmp_stall && !pmp_b1 && !clic_accept;
      pmp_b2 <= pmp_stall &&  pmp_b1 && !clic_accept;
    end
    if (pmp_stall && !pmp_b1) pmp_addr_q <= ls_addr;
    dp_r_q <= dp_r;
    dp_w_q <= dp_w;
  end
  five_sipp_es_pmp u_pmp_ls (.pmpcfg (pmpcfg_pk), .pmpaddr (pmpaddr_pk), .addr (pmp_addr_q[31:2]),
    .priv (data_priv), .allow_r (dp_r), .allow_w (dp_w), .allow_x ());
  wire         pmp_fault = pmp_b2 && ((idex_ctrl.mem_read && !dp_r_q) || (idex_ctrl.mem_write && !dp_w_q));

  wire         ex_trap     = ex_trap0 || pmp_fault;
  wire         trap_en_csr = ex_v && ex_trap && !mem_stall;
  wire [31:0]  trap_cause_csr = ex_trap0 ? trap_cause0 :
                                idex_ctrl.mem_write ? CAUSE_STORE_FAULT : CAUSE_LOAD_FAULT;
  wire [31:0]  trap_tval_csr  = ex_trap0 ? trap_tval0 : pmp_addr_q;

  // The instruction in EX completes this cycle
  wire         ex_go = ex_v && !ex_freeze && !ex_trap && !clic_accept;

  // WFI parks the core until an interrupt is pending and enabled in mie, whatever
  // the global enables, or the CLIC offers one.
  assign wfi_stall = ex_v && is_wfi && !csr_int_pending && !csr_wfi_wake && !clic_irq;

  // ---- divider --------------------------------------------------------------------
  logic [31:0] div_result;
  logic        div_done;
  five_sipp_es_divider u_div (
    .clk, .rst,
    .start     (ex_v && idex_is_div && !ex_trap && !mem_stall && !clic_accept),
    .kill      (trap_en_csr || clic_accept || rdr_q),
    .hold      (mem_stall),
    .is_signed (idex_ctrl.alu_op == ALU_DIV || idex_ctrl.alu_op == ALU_REM),
    .is_rem    (idex_ctrl.alu_op == ALU_REM || idex_ctrl.alu_op == ALU_REMU),
    .a (ex_fwd_rs1), .b (ex_fwd_rs2), .done (div_done), .result (div_result));
  // An interrupt abandons the divide; it runs again after the handler returns.
  assign div_stall = ex_v && idex_is_div && !div_done;

  // ---- pipelined multiplier and DOT8: products registered at the end of EX (DSP
  //      output registers), summed in MEM -------------------------------------------
  wire               mul_sa = (idex_ctrl.alu_op == ALU_MULH) || (idex_ctrl.alu_op == ALU_MULHSU);
  wire               mul_sb = (idex_ctrl.alu_op == ALU_MULH);
  wire signed [16:0] mul_ah = {mul_sa & ex_fwd_rs1[31], ex_fwd_rs1[31:16]};
  wire signed [16:0] mul_bh = {mul_sb & ex_fwd_rs2[31], ex_fwd_rs2[31:16]};
  wire signed [16:0] mul_al = {1'b0, ex_fwd_rs1[15:0]};
  wire signed [16:0] mul_bl = {1'b0, ex_fwd_rs2[15:0]};
  (* use_dsp = "yes" *) logic signed [33:0] mul_ll, mul_lh, mul_hl, mul_hh;
  logic signed [15:0] dot_p [0:3];
  always_ff @(posedge clk) begin
    if (!mem_stall) begin
      mul_ll <= mul_al * mul_bl;
      mul_lh <= mul_al * mul_bh;
      mul_hl <= mul_ah * mul_bl;
      mul_hh <= mul_ah * mul_bh;
      for (int k = 0; k < 4; k++)
        dot_p[k] <= $signed(ex_fwd_rs1[8*k +: 8]) * $signed(ex_fwd_rs2[8*k +: 8]);
    end
  end
  wire signed [34:0] mul_mid = mul_lh + mul_hl;
  wire        [63:0] mul_p   = {mul_hh[31:0], mul_ll[31:0]} + {{13{mul_mid[34]}}, mul_mid, 16'b0};
  wire signed [17:0] dot_sum = 18'(dot_p[0]) + 18'(dot_p[1]) + 18'(dot_p[2]) + 18'(dot_p[3]);

  // ---- CSR file ---------------------------------------------------------------------
  logic [7:0]  csr_mil;
  logic [31:0] csr_mtvt, clic_vaddr_r, clic_pend_pc_r;
  logic [3:0]  clic_pend_id_r;
  logic [7:0]  clic_pend_level_r;

  five_sipp_es_csr #(.HART_ID(0)) u_csr (
    .clk (clk), .rst (rst),
    .csr_we      (ex_go && idex_ctrl.is_csr && csr_writes),   // a read-only access writes nothing
    .csr_addr    (idex_csr_addr),
    .csr_op      (idex_funct3),
    .csr_wdata   (idex_funct3[2] ? {27'h0, idex_rs1} : ex_fwd_rs1),
    .csr_rdata   (csr_rdata),
    .csr_illegal (csr_illegal),
    .trap_en     (trap_en_csr),
    .trap_cause  (trap_cause_csr),
    .trap_pc     (clic_commit ? clic_pend_pc_r : idex_pc),
    .trap_tval   (trap_tval_csr),
    .tvec_out    (csr_tvec),
    .mret_en     (ex_go && is_mret),
    .sret_en     (ex_go && is_sret),
    .epc_out     (csr_epc),
    .mtip (mtip), .msip (msip), .meip (meip), .seip (seip),
    .int_pending (csr_int_pending),
    .int_cause   (csr_int_cause),
    .clic_irq (clic_irq), .clic_id (clic_id), .clic_level (clic_level),
    .mil_out (csr_mil), .mtvt_out (csr_mtvt),
    .clic_trap_en    (clic_commit),
    .clic_trap_id    (clic_pend_id_r),
    .clic_trap_level (clic_pend_level_r),
    .instret_inc (ex_go),
    .wfi_wake (csr_wfi_wake),
    .tvm_out (csr_tvm), .tsr_out (csr_tsr), .tw_out (csr_tw),
    .pmpcfg_out (pmpcfg_pk), .pmpaddr_out (pmpaddr_pk),
    .data_priv_out (data_priv), .pmp_active (pmp_active), .mie_out (csr_mie),
    .priv_out (csr_priv));

  // =========================================================================
  // CLIC hardware-vectored, level-preemptive trap entry.
  //   accept : the instruction in EX is abandoned (it runs again after the handler)
  //   VF_ADDR: request the handler address mem[mtvt + id*4] on the data bus
  //   VF_DATA: on dmem_valid enter the trap and jump to the address read
  // The CLIC offers an interrupt only if its level exceeds the running level.  In
  // M-mode mstatus.MIE must be set as well: a handler that wants to be preempted
  // saves mepc/mcause/mstatus and then sets MIE.
  // =========================================================================
  assign clic_accept = ex_v && clic_irq && (csr_mie || csr_priv != PRIV_M) &&
                       !mem_stall && !ex_trap && !(is_wfi && !ex_illegal);
  assign clic_commit = (vf_state == VF_DATA) && dmem_valid;

  always_ff @(posedge clk) begin
    if (rst) begin
      vf_state <= VF_IDLE;
    end else begin
      unique case (vf_state)
        VF_IDLE: if (clic_accept) begin
          vf_state          <= VF_ADDR;
          clic_pend_id_r    <= clic_id;
          clic_pend_level_r <= clic_level;
          clic_pend_pc_r    <= idex_pc;
          clic_vaddr_r      <= {csr_mtvt[31:6], clic_id, 2'b00};
        end
        VF_ADDR: vf_state <= VF_DATA;
        default: if (dmem_valid) vf_state <= VF_IDLE;
      endcase
    end
  end
  assign clic_claim    = clic_commit;
  assign clic_claim_id = clic_pend_id_r;
  assign clic_mil      = csr_mil;
  assign clic_mtvt     = csr_mtvt;

  // =========================================================================
  // Redirect
  // =========================================================================
  wire         br_taken_ex = idex_ctrl.is_jal || (idex_ctrl.is_branch && branch_taken);
  wire         is_cti      = idex_ctrl.is_branch || idex_ctrl.is_jal || idex_ctrl.is_jalr;
  // Fetch followed idex_pred_tgt if idex_pred, the next sequential PC otherwise.  Any
  // instruction can carry a stale prediction after code was modified (FENCE.I).
  wire         br_mispred  = br_taken_ex ? !(idex_pred && (idex_pred_tgt == idex_br_target)) : idex_pred;
  wire         jr_mispred  = !(idex_pred && (idex_pred_tgt == jalr_target));
  // A PMP CSR write can revoke execute permission of instructions already fetched.
  wire         pmp_csr_wr  = idex_ctrl.is_csr && (idex_csr_addr[11:5] == 7'b0011_101);   // 0x3A0..0x3BF

  always_comb begin
    ex_redirect = 1'b0;
    ex_target   = idex_seq_pc;
    if (clic_commit) begin
      ex_redirect = 1'b1; ex_target = {dmem_rdata[31:1], 1'b0};
    end else if (trap_en_csr) begin
      ex_redirect = 1'b1; ex_target = csr_tvec;
    end else if (clic_accept) begin
      ex_redirect = 1'b1; ex_target = idex_pc;         // flush; the commit redirects again
    end else if (ex_go) begin
      if (is_mret || is_sret)       begin ex_redirect = 1'b1;       ex_target = csr_epc;     end
      else if (idex_ctrl.is_jalr)   begin ex_redirect = jr_mispred; ex_target = jalr_target; end
      else if (idex_ctrl.is_jal || idex_ctrl.is_branch) begin
        ex_redirect = br_mispred; ex_target = br_taken_ex ? idex_br_target : idex_seq_pc;
      end else ex_redirect = is_fencei || pmp_csr_wr || idex_pred;
    end
  end

  always_ff @(posedge clk) begin
    if (rst) rdr_q <= 1'b0;
    else     rdr_q <= ex_redirect;
    rdr_tgt_q <= ex_target;
  end

  // ---- predictor update ----------------------------------------------------------
  wire bp_upd = ex_go && is_cti;
  wire btb_we = bp_upd && (br_taken_ex || idex_ctrl.is_jalr);
  wire ex_ret = idex_ctrl.is_jalr && ((idex_rs1 == 5'd1) || (idex_rs1 == 5'd5)) &&
                !((idex_rd == 5'd1) || (idex_rd == 5'd5));
  initial for (int i = 0; i < (1<<BHT_BITS); i++) bht[i] = 2'b01;   // weakly not-taken
  always_ff @(posedge clk) begin
    if (bp_upd && idex_ctrl.is_branch)
      bht[bht_idx(idex_pc, idex_ghist)] <= branch_taken ? ((idex_ctr == 2'b11) ? 2'b11 : idex_ctr + 2'b01)
                                               : ((idex_ctr == 2'b00) ? 2'b00 : idex_ctr - 2'b01);
    if (btb_we) begin
      btb_tag[btb_idx(idex_pc)] <= btb_tagf(idex_pc);
      btb_tgt[btb_idx(idex_pc)] <= idex_ctrl.is_jalr ? jalr_target[31:1] : idex_br_target[31:1];
      btb_typ[btb_idx(idex_pc)] <= ex_ret ? BT_RET : idex_ctrl.is_branch ? BT_BRANCH : BT_JUMP;
    end
    if (rst)                              ghist <= '0;
    else if (bp_upd && idex_ctrl.is_branch) ghist <= {ghist[GHR_BITS-2:0], branch_taken};
    if (rst)         btb_valid <= '0;
    else if (btb_we) btb_valid[btb_idx(idex_pc)] <= 1'b1;
  end

  // =========================================================================
  // EX/MEM register
  // =========================================================================
  // LR/SC reservation, resolved in EX so that SC knows before it writes.  Cleared by
  // any SC and by a trap.
  wire         ex_lr  = idex_ctrl.is_amo && (idex_instr[31:27] == 5'b00010);
  wire         ex_sc  = idex_ctrl.is_amo && (idex_instr[31:27] == 5'b00011);
  wire         ex_rmw = idex_ctrl.is_amo && idex_ctrl.mem_read && idex_ctrl.mem_write;
  logic        resv_valid;
  logic [31:2] resv_addr;
  wire         sc_ok  = resv_valid && (resv_addr == ls_addr[31:2]);
  always_ff @(posedge clk) begin
    if (rst || trap_en_csr) resv_valid <= 1'b0;
    else if (ex_go && ex_lr) begin resv_valid <= 1'b1; resv_addr <= ls_addr[31:2]; end
    else if (ex_go && ex_sc) resv_valid <= 1'b0;
  end

  // operand of a bit count: CTZ is CLZ of the reversed word
  logic [31:0] ex_bitop;
  always_comb
    for (int i = 0; i < 32; i++)
      ex_bitop[i] = (idex_ctrl.alu_op == ALU_CTZ) ? ex_fwd_rs1[31-i] : ex_fwd_rs1[i];

  logic [31:0] ex_result;
  always_comb begin
    if (ex_is_mem) ex_result = ls_addr;
    else if (idex_is_mul) ex_result = ex_bitop;       // used by CLZ/CTZ/CPOP only
    else if (idex_is_div) ex_result = div_result;
    else case (idex_ctrl.wb_sel)
      WB_CSR : ex_result = csr_rdata;
      WB_PC4 : ex_result = idex_seq_pc;
      default: ex_result = alu_result;
    endcase
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      exmem_valid <= 1'b0; exmem_reg_write <= 1'b0; exmem_bus <= 1'b0; exmem_is_rmw <= 1'b0;
      exmem_load <= 1'b0; exmem_is_sc <= 1'b0; exmem_is_mul <= 1'b0; exmem_rd <= 5'd0;
    end else if (!mem_stall) begin
      exmem_valid      <= ex_go;
      exmem_pc         <= idex_pc;
      exmem_raw        <= idex_raw;
      exmem_result     <= ex_result;
      exmem_store_data <= ex_fwd_rs2;
      exmem_rd         <= idex_rd;
      exmem_reg_write  <= idex_ctrl.reg_write;
      exmem_bus        <= ex_is_mem && !(ex_sc && !sc_ok);
      exmem_load       <= idex_ctrl.mem_read && !ex_rmw;
      exmem_is_rmw     <= ex_rmw;
      exmem_is_sc      <= ex_sc;
      exmem_sc_ok      <= sc_ok;
      exmem_amo_op     <= idex_instr[31:27];
      exmem_width      <= idex_ctrl.mem_width;
      exmem_signed     <= idex_ctrl.mem_signed;
      exmem_is_mul     <= idex_is_mul;
      exmem_mul_sel    <= (idex_ctrl.alu_op == ALU_MUL)  ? 2'd0 :
                          (idex_ctrl.alu_op == ALU_DOT8) ? 2'd2 :
                          (idex_ctrl.alu_op inside {ALU_CLZ, ALU_CTZ, ALU_CPOP}) ? 2'd3 : 2'd1;
      exmem_cpop       <= (idex_ctrl.alu_op == ALU_CPOP);
    end
  end

  // =========================================================================
  // MEM stage
  // =========================================================================
  // AMO<op> uses the bus twice: beat 0 waits for the old word, beat 1 writes
  // op(old, rs2), beat 2 waits for that write.
  logic [1:0]  amo_beat;
  logic [31:0] amo_old, amo_new;
  wire         amo_here  = exmem_valid && exmem_is_rmw;
  wire         amo_store = amo_here && (amo_beat == 2'd1);
  assign mem_stall = exmem_valid && (exmem_is_rmw ? !(amo_beat == 2'd2 && dmem_valid)
                                                  : (exmem_bus && !dmem_valid));
  always_ff @(posedge clk) begin
    if (rst) amo_beat <= 2'd0;
    else if (amo_here) begin
      if      (amo_beat == 2'd1) amo_beat <= 2'd2;
      else if (dmem_valid)       amo_beat <= (amo_beat == 2'd0) ? 2'd1 : 2'd0;
    end
    if (amo_beat == 2'd0) amo_old <= dmem_rdata;
  end

  always_comb begin
    case (exmem_amo_op)
      5'b00001: amo_new = exmem_store_data;                                 // SWAP
      5'b00000: amo_new = amo_old + exmem_store_data;                       // ADD
      5'b00100: amo_new = amo_old ^ exmem_store_data;                       // XOR
      5'b01100: amo_new = amo_old & exmem_store_data;                       // AND
      5'b01000: amo_new = amo_old | exmem_store_data;                       // OR
      5'b10000: amo_new = ($signed(amo_old) < $signed(exmem_store_data)) ? amo_old : exmem_store_data; // MIN
      5'b10100: amo_new = ($signed(amo_old) > $signed(exmem_store_data)) ? amo_old : exmem_store_data; // MAX
      5'b11000: amo_new = (amo_old < exmem_store_data) ? amo_old : exmem_store_data;  // MINU
      5'b11100: amo_new = (amo_old > exmem_store_data) ? amo_old : exmem_store_data;  // MAXU
      default:  amo_new = exmem_store_data;
    endcase
  end

  // ---- data bus, address phase ------------------------------------------------
  // Owners: an AMO write in MEM, the CLIC vector fetch, else EX.  The first two only
  // occur while EX cannot start an access.
  wire        vf_addr = (vf_state == VF_ADDR);
  wire        ex_mem  = ex_go && ex_is_mem;
  logic [3:0] ex_be;
  always_comb begin
    case (idex_ctrl.mem_width)
      MW_BYTE: ex_be = 4'b0001 << ls_addr[1:0];
      MW_HALF: ex_be = ls_addr[1] ? 4'b1100 : 4'b0011;
      default: ex_be = 4'b1111;
    endcase
  end
  wire [31:0] ex_wdata = (idex_ctrl.mem_width == MW_BYTE) ? {4{ex_fwd_rs2[7:0]}} :
                         (idex_ctrl.mem_width == MW_HALF) ? {2{ex_fwd_rs2[15:0]}} : ex_fwd_rs2;
  assign dmem_addr  = amo_store ? exmem_result : vf_addr ? clic_vaddr_r : ls_addr;
  assign dmem_wdata = amo_store ? amo_new      : ex_wdata;
  assign dmem_be    = (amo_store || vf_addr) ? 4'b1111 : ex_be;
  assign dmem_we    = amo_store || (ex_mem && idex_ctrl.mem_write && !idex_ctrl.mem_read && !(ex_sc && !sc_ok));
  assign dmem_re    = vf_addr   || (ex_mem && idex_ctrl.mem_read);

  logic [5:0] bit_count;
  five_sipp_es_bitcount u_bitcount (.a (exmem_result), .cpop (exmem_cpop), .count (bit_count));

  // ---- result --------------------------------------------------------------------
  wire  [31:0] ld_sh = dmem_rdata >> {exmem_result[1:0], 3'b000};
  logic [31:0] load_data, mem_result;
  always_comb begin
    case (exmem_width)
      MW_BYTE: load_data = {{24{exmem_signed & ld_sh[7]}},  ld_sh[7:0]};
      MW_HALF: load_data = {{16{exmem_signed & ld_sh[15]}}, ld_sh[15:0]};
      default: load_data = dmem_rdata;
    endcase
    if      (exmem_is_rmw) mem_result = amo_old;
    else if (exmem_is_sc)  mem_result = {31'h0, !exmem_sc_ok};
    else if (exmem_load)   mem_result = load_data;
    else if (exmem_is_mul) begin
      unique case (exmem_mul_sel)
        2'd0: mem_result = mul_p[31:0];
        2'd1: mem_result = mul_p[63:32];
        2'd2: mem_result = {{14{dot_sum[17]}}, dot_sum};
        2'd3: mem_result = {26'h0, bit_count};
      endcase
    end
    else                   mem_result = exmem_result;
  end

  // =========================================================================
  // MEM/WB register and write-back
  // =========================================================================
  always_ff @(posedge clk) begin
    if (rst) begin
      memwb_valid <= 1'b0; memwb_reg_write <= 1'b0; memwb_rd <= 5'd0;
    end else begin
      memwb_valid <= exmem_valid && !mem_stall;
      if (!mem_stall) begin
        memwb_pc        <= exmem_pc;
        memwb_raw       <= exmem_raw;
        memwb_result    <= mem_result;
        memwb_rd        <= exmem_rd;
        memwb_reg_write <= exmem_reg_write;
      end
    end
  end

  assign retire_valid  = memwb_valid;
  assign retire_pc     = memwb_pc;
  assign retire_instr  = memwb_raw;
  assign retire_rd_we  = wb_reg_we;
  assign retire_rd     = memwb_rd;
  assign retire_rd_val = memwb_result;

  // =========================================================================
  // HALTED -- a trap was taken with no handler installed (vector base 0)
  // =========================================================================
  always_ff @(posedge clk) begin
    if (rst) halted <= 1'b0;
    else if (trap_en_csr && (csr_tvec == 32'h0)) halted <= 1'b1;
  end

endmodule

`default_nettype wire
