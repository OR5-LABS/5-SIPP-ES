// ============================================================================
// five_sipp_es_core.sv — 5-SIPP-ES RV32IMAC 5-stage in-order pipeline (IF→ID→EX→MEM→WB)
// RV32C: halfword-granular PC, 16-bit instructions expanded in IF
// (five_sipp_es_compress), 32-bit instructions that straddle a word boundary are
// assembled from a one-halfword fetch buffer (see the IF stage).
// Adds, relative to a basic M-mode core:
//   - S+U privilege modes with mstatus.MPP / SPP
//   - Trap delegation (medeleg / mideleg)
//   - SRET, MRET
//   - ECALL cause derived from current privilege
//   - PMP enforcement on data load/store (8 entries)
//
// Synthesizable RTL except the testbench. always_ff/always_comb only.
// ============================================================================

`default_nettype none

module five_sipp_es_core
  import five_sipp_es_pkg::*;
#(
  parameter RESET_ADDR = 32'h0000_0000
)(
  input  logic        clk, rst,
  // Instruction memory
  output logic [31:0] imem_addr,
  input  logic [31:0] imem_rdata,
  // Data memory
  output logic [31:0] dmem_addr,
  output logic [31:0] dmem_wdata,
  output logic [3:0]  dmem_be,
  output logic        dmem_we,
  output logic        dmem_re,
  input  logic [31:0] dmem_rdata,
  input  logic        dmem_valid,
  // Interrupts
  input  logic        mtip, msip, meip, seip,
  // ----- CLIC (Core-Local Interrupt Controller) -----
  input  logic        clic_irq,       // level-gated interrupt offered by CLIC
  input  logic [3:0]  clic_id,        // its id
  input  logic [7:0]  clic_level,     // its level
  output logic [7:0]  clic_mil,       // core's current running interrupt level
  output logic [31:0] clic_mtvt,      // vector-table base (mtvt), exported for wiring
  output logic        clic_claim,     // one-cycle accept pulse
  output logic [3:0]  clic_claim_id,  // accepted id
  // Debug
  output logic        halted
);

  // =========================================================================
  // IF Stage
  // =========================================================================
  logic [31:0] pc_if, pc_if_next;
  logic        ex_redirect;
  logic [31:0] ex_target;
  logic        stall_if, stall_id, flush_id, flush_ex;
  logic        mem_stall, full_stall;
  logic        wfi_stall;               // asserted while parked on WFI (low-power halt)
  // CLIC hardware-vectored trap-entry FSM stall (fetching table[id])
  logic        clic_vfetch_active;
  logic        div_stall;               // DIV/REM still computing in EX
  assign full_stall = mem_stall || wfi_stall || clic_vfetch_active || div_stall;
  // MEM/WB keeps moving under a divide or WFI stall: the older instruction in
  // MEM must retire.  EX/MEM takes bubbles, so nothing runs twice.
  wire         mem_hold   = full_stall && !div_stall && !wfi_stall;

  // -------------------------------------------------------------------------
  // Fetch.  The instruction port reads one aligned 32-bit word per cycle
  // (combinational, 0-cycle).  pc_if is halfword aligned (IALIGN=16):
  //   pc[1]=0 : the word at pc holds a whole 16-bit instruction (low half)
  //             or a whole 32-bit instruction.
  //   pc[1]=1 : the instruction starts in the upper half of the word at pc-2.
  //             A 16-bit one is complete; a 32-bit one straddles into the
  //             next word.
  // The fetch buffer (fb_*) keeps the upper halfword of the last word read,
  // tagged with its address.  When pc[1]=1 and the buffer holds that
  // halfword, the port reads the NEXT word instead, so a straddling 32-bit
  // instruction is {next[15:0], fb} and is fetched in one cycle; its own
  // upper half is buffered for the instruction after it.  Straight-line code
  // therefore never loses a cycle.  Only after a redirect (which empties
  // the buffer) onto a straddling 32-bit instruction does fetch spend one
  // extra cycle: it buffers the low half and inserts a bubble into IF/ID.
  // -------------------------------------------------------------------------
  logic [15:0] fb_data;
  logic [31:0] fb_pc;
  logic        fb_valid;
  logic        fb_hit;          // fb holds the halfword at pc_if
  logic [15:0] if_lo;           // first halfword of the instruction at pc_if
  logic        if_ok;           // a complete instruction is available
  logic        if_rvc;          // it is a 16-bit instruction
  logic [31:0] if_raw;          // its bits (16-bit: zero-extended)
  logic [31:0] if_instr;        // its 32-bit (expanded) form
  logic        if_c_illegal;    // illegal / reserved 16-bit encoding
  logic [31:0] if_c_instr32;
  logic        if_advance;      // IF/ID takes the fetch result this cycle

  assign fb_hit    = fb_valid && pc_if[1] && (fb_pc == pc_if);
  assign imem_addr = {pc_if[31:2], 2'b00} + (fb_hit ? 32'd4 : 32'd0);
  assign if_lo     = fb_hit   ? fb_data
                   : pc_if[1] ? imem_rdata[31:16] : imem_rdata[15:0];

  always_comb begin
    if (if_rvc) begin
      if_ok  = 1'b1;
      if_raw = {16'h0, if_lo};
    end else if (!pc_if[1]) begin
      if_ok  = 1'b1;
      if_raw = imem_rdata;
    end else if (fb_hit) begin
      if_ok  = 1'b1;
      if_raw = {imem_rdata[15:0], fb_data};
    end else begin
      if_ok  = 1'b0;             // upper half not yet available
      if_raw = {imem_rdata[15:0], if_lo};
    end
  end

  // The expander is the single source of truth for the instruction length:
  // if_rvc comes straight out of it and drives both the fetch path above and
  // the PC increment below.
  five_sipp_es_compress u_rvc (
    .instr16       (if_lo),
    .instr32       (if_c_instr32),
    .is_compressed (if_rvc),
    .illegal       (if_c_illegal)
  );

  // An illegal 16-bit encoding expands to 32'h0, which the decoder rejects
  // as illegal; mtval then reports the original 16 bits (if_raw).
  assign if_instr = if_rvc ? (if_c_illegal ? 32'h0 : if_c_instr32) : if_raw;

  // -------------------------------------------------------------------------
  // Branch prediction.  The target of JAL / Bxx comes from the instruction just
  // fetched, so no target buffer is needed; Bxx direction from 2-bit counters;
  // returns from a small return-address stack.  EX checks every prediction, so
  // a wrong guess costs cycles only.
  // -------------------------------------------------------------------------
  logic [1:0]  bht [0:255];
  logic [31:0] ras [0:7];
  logic [2:0]  ras_ptr;
  logic [3:0]  ras_cnt;
  wire         f_jal   = if_instr[6:0] == 7'b1101111;
  wire         f_jalr  = if_instr[6:0] == 7'b1100111;
  wire         f_br    = if_instr[6:0] == 7'b1100011;
  wire         rd_link = (if_instr[11:7]  == 5'd1) || (if_instr[11:7]  == 5'd5);
  wire         rs_link = (if_instr[19:15] == 5'd1) || (if_instr[19:15] == 5'd5);
  wire         f_ret   = f_jalr && rs_link && !rd_link;
  wire         f_call  = (f_jal || f_jalr) && rd_link;
  wire [31:0]  f_imm   = f_jal
    ? {{12{if_instr[31]}}, if_instr[19:12], if_instr[20], if_instr[30:21], 1'b0}
    : {{20{if_instr[31]}}, if_instr[7], if_instr[30:25], if_instr[11:8], 1'b0};
  wire         pred_taken  = if_ok && (f_jal || (f_br && bht[pc_if[8:1]][1]) ||
                                       (f_ret && (ras_cnt != 4'd0)));
  wire [31:0]  pred_target = f_ret ? ras[ras_ptr - 3'd1] : pc_if + f_imm;
  wire [31:0]  if_seq_pc   = pc_if + (if_rvc ? 32'd2 : 32'd4);

  always_ff @(posedge clk) begin
    if (rst) begin
      ras_ptr <= 3'd0; ras_cnt <= 4'd0;
    end else if (if_advance && if_ok) begin
      if (f_call) begin
        ras[ras_ptr] <= if_seq_pc;
        ras_ptr      <= ras_ptr + 3'd1;
        if (ras_cnt != 4'd8) ras_cnt <= ras_cnt + 4'd1;
      end else if (f_ret && (ras_cnt != 4'd0)) begin
        ras_ptr <= ras_ptr - 3'd1;
        ras_cnt <= ras_cnt - 4'd1;
      end
    end
  end

  logic        ifid_pred, idex_pred;
  logic [31:0] ifid_pred_tgt, idex_pred_tgt;

  always_ff @(posedge clk) begin
    if (rst || (flush_ifid && !full_stall) || clic_trap_commit) begin
      ifid_pred <= 1'b0; ifid_pred_tgt <= 32'h0;
    end else if (if_advance) begin
      ifid_pred <= pred_taken; ifid_pred_tgt <= pred_target;
    end
  end

  always_comb begin
    // The CLIC vector-fetch commit redirects PC to the fetched handler even
    // though full_stall is still asserted this cycle (vfetch drops next cycle).
    if      (clic_trap_commit) pc_if_next = ex_target;
    else if (full_stall)   pc_if_next = pc_if;
    else if (ex_redirect)  pc_if_next = ex_target;
    else if (stall_if)     pc_if_next = pc_if;
    else if (!if_ok)       pc_if_next = pc_if;
    else if (pred_taken)   pc_if_next = pred_target;
    else                   pc_if_next = if_seq_pc;
  end

  always_ff @(posedge clk) begin
    if (rst) pc_if <= RESET_ADDR;
    else     pc_if <= pc_if_next;
  end

  // =========================================================================
  // IF/ID register — imem is combinational (0-cycle read), so the word
  // arriving on imem_rdata corresponds to the current imem_addr.
  // =========================================================================
  logic [31:0] ifid_pc;
  logic        ifid_valid;
  logic [31:0] ifid_instr;      // 32-bit form (16-bit instructions expanded)
  logic [31:0] ifid_raw;        // original bits (mtval on illegal instruction)
  logic        ifid_rvc;        // 16-bit instruction (length 2)
  localparam logic [31:0] NOP_INSTR = 32'h0000_0013;

  logic flush_ifid;
  assign flush_ifid = (ex_redirect && !full_stall) || clic_accept || clic_trap_commit;
  assign if_advance = !full_stall && !flush_ifid && !stall_if;

  always_ff @(posedge clk) begin
    if (rst) begin
      ifid_pc <= 32'h0; ifid_valid <= 1'b0; ifid_instr <= NOP_INSTR;
      ifid_raw <= NOP_INSTR; ifid_rvc <= 1'b0;
    end else if (full_stall) begin
      // hold
    end else if (flush_ifid) begin
      ifid_pc <= 32'h0; ifid_valid <= 1'b0; ifid_instr <= NOP_INSTR;
      ifid_raw <= NOP_INSTR; ifid_rvc <= 1'b0;
    end else if (stall_if) begin
      // hold (load-use bubble flushes ID/EX externally)
    end else if (!if_ok) begin
      // straddling instruction: first half buffered this cycle, send a bubble
      ifid_pc <= 32'h0; ifid_valid <= 1'b0; ifid_instr <= NOP_INSTR;
      ifid_raw <= NOP_INSTR; ifid_rvc <= 1'b0;
    end else begin
      ifid_pc    <= pc_if;
      ifid_valid <= 1'b1;
      ifid_instr <= if_instr;
      ifid_raw   <= if_raw;
      ifid_rvc   <= if_rvc;
    end
  end

  // Fetch buffer: whenever fetch advances, keep the upper half of the word
  // just read; a redirect empties it (reaching code rewritten after FENCE.I
  // always involves a jump, branch or trap, so it never sees a stale half).
  always_ff @(posedge clk) begin
    if (rst) begin
      fb_valid <= 1'b0; fb_pc <= 32'h0; fb_data <= 16'h0;
    end else if (full_stall) begin
      // hold
    end else if (flush_ifid) begin
      fb_valid <= 1'b0;
    end else if (if_advance) begin
      fb_valid <= 1'b1;
      fb_pc    <= imem_addr + 32'd2;
      fb_data  <= imem_rdata[31:16];
    end
  end

  // =========================================================================
  // ID Stage
  // =========================================================================
  logic [4:0]  id_rs1, id_rs2, id_rd;
  logic [31:0] id_imm;
  ctrl_t       id_ctrl;
  logic [11:0] id_csr_addr;
  logic [2:0]  id_funct3;
  logic [6:0]  id_funct7;
  logic [4:0]  id_amo_op;
  priv_t       id_priv;

  logic [31:0] id_rs1_data, id_rs2_data;

  logic        wb_reg_we;
  logic [4:0]  wb_rd;
  logic [31:0] wb_wdata;

  five_sipp_es_decode u_decode (
    .instr    (ifid_instr),
    .priv     (id_priv),
    .rs1      (id_rs1),     .rs2      (id_rs2),     .rd       (id_rd),
    .imm      (id_imm),     .ctrl     (id_ctrl),
    .csr_addr (id_csr_addr),.funct3   (id_funct3),  .funct7   (id_funct7),
    .amo_op   (id_amo_op)
  );

  five_sipp_es_regfile u_regfile (
    .clk      (clk),
    .we       (wb_reg_we),
    .rs1      (id_rs1),     .rs2      (id_rs2),     .rd       (wb_rd),
    .wdata    (wb_wdata),
    .rs1_data (id_rs1_data),.rs2_data (id_rs2_data)
  );

  // =========================================================================
  // ID/EX register
  // =========================================================================
  logic [31:0] idex_pc;
  logic [31:0] idex_instr;
  logic [31:0] idex_raw;
  logic        idex_rvc;
  logic [31:0] idex_rs1_data, idex_rs2_data;
  logic [4:0]  idex_rs1, idex_rs2, idex_rd;
  logic [31:0] idex_imm;
  ctrl_t       idex_ctrl;
  logic [11:0] idex_csr_addr;
  logic [2:0]  idex_funct3;
  logic        idex_valid;

  // The load-use bubble is inserted only when the pipe advances: flushing ID/EX
  // during a memory stall destroyed the load sitting in EX (a load directly
  // behind a stalled store, followed by a use of its result, was lost).
  logic flush_idex;
  assign flush_idex = ((flush_id || ex_redirect) && !full_stall) || clic_accept || clic_trap_commit;

  always_ff @(posedge clk) begin
    if (rst || flush_idex) begin
      idex_pc <= 32'h0; idex_instr <= NOP_INSTR;
      idex_raw <= NOP_INSTR; idex_rvc <= 1'b0;
      idex_rs1_data <= 32'h0; idex_rs2_data <= 32'h0;
      idex_rs1 <= 5'h0; idex_rs2 <= 5'h0; idex_rd <= 5'h0;
      idex_imm <= 32'h0; idex_ctrl <= '0;
      idex_csr_addr <= 12'h0; idex_funct3 <= 3'h0; idex_valid <= 1'b0;
    end else if (full_stall || stall_id) begin
      // hold
    end else begin
      idex_pc       <= ifid_pc;
      idex_instr    <= ifid_instr;
      idex_raw      <= ifid_raw;
      idex_rvc      <= ifid_rvc;
      idex_rs1_data <= id_rs1_data;
      idex_rs2_data <= id_rs2_data;
      idex_rs1      <= id_rs1;
      idex_rs2      <= id_rs2;
      idex_rd       <= id_rd;
      idex_imm      <= id_imm;
      idex_ctrl     <= id_ctrl;
      idex_csr_addr <= id_csr_addr;
      idex_funct3   <= id_funct3;
      idex_valid    <= ifid_valid;
    end
  end

  always_ff @(posedge clk) begin
    if (rst || flush_idex) begin
      idex_pred <= 1'b0; idex_pred_tgt <= 32'h0;
    end else if (!(full_stall || stall_id)) begin
      idex_pred <= ifid_pred && ifid_valid; idex_pred_tgt <= ifid_pred_tgt;
    end
  end

  // =========================================================================
  // EX Stage
  // =========================================================================
  logic [31:0] ex_fwd_rs1, ex_fwd_rs2;

  logic        exmem_valid, exmem_reg_write;
  logic [4:0]  exmem_rd;
  logic [31:0] exmem_alu_result;
  logic        memwb_valid, memwb_reg_write;
  logic [4:0]  memwb_rd;
  logic [31:0] memwb_result;
  logic [31:0] exmem_result;             // forward decl for slang -- driven below

  five_sipp_es_hazard u_hazard (
    .idex_valid       (idex_valid),
    .idex_mem_read    (idex_ctrl.is_load),
    .idex_rd          (idex_rd),
    .exmem_valid      (exmem_valid),
    .exmem_reg_write  (exmem_reg_write),
    .exmem_rd         (exmem_rd),
    .exmem_alu_result (exmem_result),
    .memwb_valid      (memwb_valid),
    .memwb_reg_write  (memwb_reg_write),
    .memwb_rd         (memwb_rd),
    .memwb_result     (memwb_result),
    .id_rs1           (id_rs1),
    .id_rs2           (id_rs2),
    .ex_rs1           (idex_rs1),
    .ex_rs2           (idex_rs2),
    .ex_rs1_orig      (idex_rs1_data),
    .ex_rs2_orig      (idex_rs2_data),
    .stall_if         (stall_if),
    .stall_id         (stall_id),
    .flush_id         (flush_id),
    .flush_ex         (flush_ex),
    .fwd_rs1          (ex_fwd_rs1),
    .fwd_rs2          (ex_fwd_rs2)
  );

  logic [31:0] alu_a, alu_b, alu_result;
  logic        alu_zero;

  always_comb begin
    if (idex_ctrl.is_auipc || idex_ctrl.is_jal) alu_a = idex_pc;
    else                                        alu_a = ex_fwd_rs1;
    alu_b = idex_ctrl.use_imm ? idex_imm : ex_fwd_rs2;
  end

  logic [31:0] alu_comb, div_result;
  logic        div_done, ex_trap_pending;
  five_sipp_es_alu u_alu (.a(alu_a), .b(alu_b), .op(idex_ctrl.alu_op),
                   .result(alu_comb), .zero(alu_zero));

  wire is_div = idex_valid && ((idex_ctrl.alu_op == ALU_DIV)  || (idex_ctrl.alu_op == ALU_DIVU) ||
                               (idex_ctrl.alu_op == ALU_REM)  || (idex_ctrl.alu_op == ALU_REMU));
  // Operands are latched on the first cycle: forwarding sources drain afterwards.
  five_sipp_es_divider u_div (
    .clk, .rst,
    .start     (is_div && !mem_stall && !clic_vfetch_active),
    .kill      (flush_idex || ex_trap_pending),
    .hold      (full_stall),
    .is_signed ((idex_ctrl.alu_op == ALU_DIV) || (idex_ctrl.alu_op == ALU_REM)),
    .is_rem    ((idex_ctrl.alu_op == ALU_REM) || (idex_ctrl.alu_op == ALU_REMU)),
    .a (alu_a), .b (alu_b), .done (div_done), .result (div_result));
  assign alu_result = is_div ? div_result : alu_comb;
  // An interrupt or MEM trap abandons the divide; it re-executes after return.
  assign div_stall  = is_div && !div_done && !mem_stall && !clic_vfetch_active &&
                      !ex_trap_pending && !mem_trap_en;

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

  logic [31:0] jalr_target_pre;
  logic [31:0] jalr_target;
  assign jalr_target_pre = ex_fwd_rs1 + idex_imm;
  assign jalr_target     = {jalr_target_pre[31:1], 1'b0};

  logic [31:0] ex_pc4;
  assign ex_pc4 = idex_pc + (idex_rvc ? 32'd2 : 32'd4);   // link = pc + length

  // Branch target is PC+imm.  We cannot reuse alu_result because the ALU is
  // wired to compute the comparison (e.g. SUB) using rs1/rs2 as operands.
  logic [31:0] branch_target;
  assign branch_target = idex_pc + idex_imm;

  // System instruction sub-types
  logic is_ecall, is_ebreak, is_mret, is_sret, is_wfi, is_sfence;
  always_comb begin
    is_ecall  = idex_ctrl.is_system && (idex_instr[31:20] == 12'h000);
    is_ebreak = idex_ctrl.is_system && (idex_instr[31:20] == 12'h001);
    is_mret   = idex_ctrl.is_system && (idex_instr[31:20] == 12'h302);
    is_sret   = idex_ctrl.is_system && (idex_instr[31:20] == 12'h102);
    is_wfi    = idex_ctrl.is_system && (idex_instr[31:20] == 12'h105);
    is_sfence = idex_ctrl.is_system && (idex_instr[31:25] == 7'b000_1001);
  end

  // CSR interface
  logic        csr_we;
  logic [31:0] csr_rdata;
  logic        csr_illegal;
  logic [31:0] csr_tvec;
  logic [31:0] csr_epc;
  logic        csr_int_pending;
  logic [31:0] csr_int_cause;
  priv_t       csr_priv;
  // The CSR file exports the PMP state as packed arrays (Icarus 12 does not
  // propagate unpacked-array *output* ports -- the PMP unit used to see an
  // all-X configuration, so no entry ever matched and every S/U-mode access
  // faulted).  Unpack here for the PMP checkers.
  logic [PMP_N-1:0][7:0]  pmpcfg_pk;
  logic [PMP_N-1:0][31:0] pmpaddr_pk;
  logic [7:0]  pmpcfg_arr  [0:PMP_N-1];
  logic [31:0] pmpaddr_arr [0:PMP_N-1];
  for (genvar gp = 0; gp < PMP_N; gp++) begin : pmp_unpack
    assign pmpcfg_arr [gp] = pmpcfg_pk [gp];
    assign pmpaddr_arr[gp] = pmpaddr_pk[gp];
  end

  assign csr_we = idex_ctrl.is_csr && idex_valid && !full_stall;

  // CSR source operand: CSRRWI/CSRRSI/CSRRCI use the 5-bit rs1 *field* as an
  // immediate (previously the value of register x[rs1] was used instead).
  logic [31:0] csr_src;
  assign csr_src = idex_funct3[2] ? {27'h0, idex_rs1} : ex_fwd_rs1;

  // CSR access checks (privileged spec 2.1): csr[9:8] is the lowest privilege
  // allowed to access the CSR, and csr[11:10] == 2'b11 marks it read-only.
  // CSRRW/CSRRWI always write; CSRRS/CSRRC(I) write only when rs1/uimm != 0.
  logic csr_writes, csr_access_fault;
  assign csr_writes       = (idex_funct3[1:0] == 2'b01) || (idex_rs1 != 5'd0);
  assign csr_access_fault = idex_ctrl.is_csr
                          && ((idex_csr_addr[9:8] > csr_priv)
                              || ((idex_csr_addr[11:10] == 2'b11) && csr_writes));

  // Trap virtualization (mstatus.TVM/TSR/TW): in S-mode, satp accesses and
  // SFENCE.VMA trap when TVM=1 and SRET traps when TSR=1; WFI below M-mode
  // traps when TW=1.
  logic csr_wfi_wake, csr_tvm, csr_tsr, csr_tw, tvm_tsr_tw_fault;
  assign tvm_tsr_tw_fault =
      ((csr_priv == PRIV_S) && ((csr_tvm && (is_sfence ||
                                   (idex_ctrl.is_csr && idex_csr_addr == 12'h180)))
                                || (csr_tsr && is_sret)))
   || ((csr_priv != PRIV_M) && csr_tw && is_wfi);

  // Instruction-address-misaligned: with C, IALIGN=16, so only a target with
  // bit 0 set is misaligned.  Branch/JAL offsets are even and JALR clears
  // bit 0, so this cannot fire; it is kept as a guard.
  logic        jump_taken, jump_misaligned;
  logic [31:0] jump_target;
  always_comb begin
    jump_taken  = idex_valid && (idex_ctrl.is_jalr || idex_ctrl.is_jal ||
                                 (idex_ctrl.is_branch && branch_taken));
    jump_target = idex_ctrl.is_jalr ? jalr_target :
                  idex_ctrl.is_jal  ? alu_result  : branch_target;
    jump_misaligned = jump_taken && jump_target[0];
  end

  // EX-stage trap detection
  logic        ex_trap_en;
  logic [31:0] ex_trap_cause, ex_trap_tval;

  always_comb begin
    ex_trap_en    = 1'b0;
    ex_trap_cause = 32'h0;
    ex_trap_tval  = 32'h0;
    if (csr_int_pending && idex_valid) begin
      ex_trap_en    = 1'b1;
      ex_trap_cause = csr_int_cause;
    end else if (jump_misaligned) begin
      ex_trap_en    = 1'b1;
      ex_trap_cause = CAUSE_INST_ALIGN;
      ex_trap_tval  = jump_target;
    end else if (idex_valid && is_ecall) begin
      ex_trap_en    = 1'b1;
      case (csr_priv)
        PRIV_U:  ex_trap_cause = CAUSE_ECALL_U;
        PRIV_S:  ex_trap_cause = CAUSE_ECALL_S;
        default: ex_trap_cause = CAUSE_ECALL_M;
      endcase
    end else if (idex_valid && is_ebreak) begin
      ex_trap_en    = 1'b1;
      ex_trap_cause = CAUSE_BREAKPOINT;
      ex_trap_tval  = idex_pc;
    end else if (idex_valid && (idex_ctrl.is_illegal || csr_access_fault
                                || tvm_tsr_tw_fault)) begin
      ex_trap_en    = 1'b1;
      ex_trap_cause = CAUSE_ILLEGAL;
      ex_trap_tval  = idex_raw;     // faulting bits (16-bit: zero-extended)
    end
  end

  // -------------------------------------------------------------------------
  // WFI low-power halt.
  //   When a valid WFI reaches EX and no enabled interrupt is pending, park the
  //   whole pipeline (full_stall) holding WFI in EX.  The parking condition drops
  //   the cycle csr_int_pending rises, so full_stall deasserts and the normal
  //   interrupt-trap redirect (ex_trap_en -> mtvec) proceeds.  A pending mem_stall
  //   takes priority so we never park mid memory access.
  // -------------------------------------------------------------------------
  always_comb begin
    wfi_stall = is_wfi && idex_valid && !mem_stall && !mem_trap_en && !ex_trap_en
             && !csr_int_pending && !csr_wfi_wake && !clic_irq;
  end

  // An interrupt taken with WFI in EX completes the WFI: mepc = pc + 4 (WFI has
  // no 16-bit form).  A WFI that would trap under mstatus.TW is not completed.
  wire        wfi_completes = is_wfi && idex_valid && !((csr_priv != PRIV_M) && csr_tw);
  wire [31:0] int_resume_pc = wfi_completes ? idex_pc + 32'd4 : idex_pc;

  // MEM-stage trap signals (forward declarations)
  logic        mem_trap_en;
  logic [31:0] mem_trap_cause, mem_trap_tval, mem_trap_pc;

  // -------------------------------------------------------------------------
  // CLIC hardware-vectored trap entry (forward declarations).
  //   FSM: IDLE -> VFETCH (issue load of mtvt+id*4) -> accept on dmem_valid.
  // -------------------------------------------------------------------------
  logic        clic_accept;            // decide to accept the CLIC offer this cycle
  logic        clic_vfetch_start;      // enter VFETCH next cycle
  logic [31:0] clic_vaddr_r;           // latched vector-table pointer address
  logic [3:0]  clic_pend_id_r;         // latched accepted id
  logic [7:0]  clic_pend_level_r;      // latched accepted level
  logic [31:0] clic_pend_pc_r;         // PC of the interrupted instruction
  logic        clic_trap_commit;       // final accept cycle (vector fetched)
  logic [31:0] clic_target;            // fetched handler address
  logic [7:0]  csr_mil;                // core's current running level (from CSR)
  logic [31:0] csr_mtvt;               // mtvt base (from CSR)

  logic        trap_en_csr;
  logic [31:0] trap_cause_csr, trap_tval_csr, trap_pc_csr;
  always_comb begin
    if (clic_trap_commit) begin
      // CLIC accept owns the CSR this cycle: it drives mepc via trap_pc.  The
      // standard trap path is suppressed (clic_trap_en handled separately in
      // the CSR, but keep trap_en_csr low so both don't fire).
      trap_en_csr    = 1'b0;
      trap_cause_csr = 32'h0;
      trap_tval_csr  = 32'h0;
      trap_pc_csr    = clic_pend_pc_r;
    end else if (mem_trap_en) begin
      trap_en_csr    = 1'b1;
      trap_cause_csr = mem_trap_cause;
      trap_tval_csr  = mem_trap_tval;
      trap_pc_csr    = mem_trap_pc;
    end else begin
      trap_en_csr    = ex_trap_en;
      trap_cause_csr = ex_trap_cause;
      trap_tval_csr  = ex_trap_tval;
      // interrupts resume after a WFI; exceptions report the instruction itself
      trap_pc_csr    = csr_int_pending ? int_resume_pc : idex_pc;
    end
  end

  five_sipp_es_csr #(.HART_ID(0)) u_csr (
    .clk         (clk),         .rst         (rst),
    .csr_we      (csr_we),
    .csr_addr    (idex_csr_addr),
    .csr_op      (idex_funct3),
    .csr_wdata   (csr_src),
    .csr_rdata   (csr_rdata),
    .csr_illegal (csr_illegal),
    .trap_en     (trap_en_csr),
    .trap_cause  (trap_cause_csr),
    .trap_pc     (trap_pc_csr),
    .trap_tval   (trap_tval_csr),
    .tvec_out    (csr_tvec),
    .mret_en     (is_mret && idex_valid && !full_stall),
    .sret_en     (is_sret && idex_valid && !full_stall),
    .epc_out     (csr_epc),
    .mtip        (mtip),        .msip        (msip),
    .meip        (meip),        .seip        (seip),
    .int_pending (csr_int_pending),
    .int_cause   (csr_int_cause),
    .clic_irq        (clic_irq),
    .clic_id         (clic_id),
    .clic_level      (clic_level),
    .mil_out         (csr_mil),
    .mtvt_out        (csr_mtvt),
    .clic_trap_en    (clic_trap_commit),
    .clic_trap_id    (clic_pend_id_r),
    .clic_trap_level (clic_pend_level_r),
    .instret_inc (instret_inc),
    .instret_dec (mem_trap_en && !clic_trap_commit),
    .wfi_wake    (csr_wfi_wake),
    .tvm_out     (csr_tvm),
    .tsr_out     (csr_tsr),
    .tw_out      (csr_tw),
    .pmpcfg_out  (pmpcfg_pk),
    .pmpaddr_out (pmpaddr_pk),
    .priv_out    (csr_priv)
  );

  assign id_priv = csr_priv;

  // FENCE.I (Zifencei): flush younger instructions and refetch from pc+4
  wire is_fencei = idex_valid && (idex_instr[6:0] == 7'b0001111) &&
                   (idex_instr[14:12] == 3'b001);

  wire [31:0] ex_seq_pc    = idex_pc + (idex_rvc ? 32'd2 : 32'd4);
  wire [31:0] ex_pred_next = idex_pred ? idex_pred_tgt : ex_seq_pc;

  // Train the direction counters when a branch leaves EX.
  initial for (int i = 0; i < 256; i++) bht[i] = 2'b01;   // weakly not-taken
  always_ff @(posedge clk)
    if (!rst && idex_valid && idex_ctrl.is_branch && !full_stall) begin
      if (branch_taken) begin
        if (bht[idex_pc[8:1]] != 2'b11) bht[idex_pc[8:1]] <= bht[idex_pc[8:1]] + 2'b01;
      end else if (bht[idex_pc[8:1]] != 2'b00) bht[idex_pc[8:1]] <= bht[idex_pc[8:1]] - 2'b01;
    end

  // Pipeline redirect
  always_comb begin
    ex_redirect = 1'b0;
    ex_target   = 32'h0;
    if (clic_trap_commit) begin
      // Hardware-vectored CLIC entry: jump to the fetched table entry.  This
      // fires on the final vfetch cycle even though full_stall is still high.
      ex_redirect = 1'b1;
      ex_target   = clic_target;
    end else if (full_stall) begin
      ex_redirect = 1'b0;
    end else if (trap_en_csr) begin
      ex_redirect = 1'b1;
      ex_target   = csr_tvec;
    end else if (idex_valid && (is_mret || is_sret)) begin
      ex_redirect = 1'b1;
      ex_target   = csr_epc;
    end else if (idex_valid && idex_ctrl.is_jalr) begin
      ex_redirect = (jalr_target != ex_pred_next);
      ex_target   = jalr_target;
    end else if (idex_valid && idex_ctrl.is_jal) begin
      ex_redirect = (alu_result != ex_pred_next);
      ex_target   = alu_result;
    end else if (idex_valid && idex_ctrl.is_branch) begin
      ex_target   = branch_taken ? branch_target : ex_seq_pc;
      ex_redirect = (ex_target != ex_pred_next);
    end else if (is_fencei) begin
      ex_redirect = 1'b1;
      ex_target   = idex_pc + 32'd4;
    end
  end

  // =========================================================================
  // CLIC hardware-vectored, level-preemptive trap-entry FSM.
  //
  // When the CLIC offers an interrupt (already level-gated for preemption in
  // the CLIC block) and a valid instruction sits at the EX boundary with no
  // competing exception, we:
  //   1. latch the interrupted PC, the id, the level, and the vector-table
  //      pointer address mtvt + id*4;
  //   2. enter VFETCH, stalling the pipe and issuing a data-bus read of that
  //      pointer to obtain the handler address (real hardware vectoring);
  //   3. on read-valid, commit: push the running level (in the CSR), latch
  //      mepc/mcause, pulse claim to clear CLIC pending, and redirect PC to the
  //      fetched handler address.
  // Preemption falls out for free: the CLIC only raises clic_irq when the best
  // pending level exceeds the core's running level (csr_mil), so a handler is
  // interrupted only by a strictly higher level; equal/lower is held pending.
  // =========================================================================
  logic vfetch_r;
  assign clic_vfetch_active = vfetch_r;

  // Accept the offer at an instruction boundary with no competing trap.
  assign ex_trap_pending = ex_trap_en;

  assign clic_accept = clic_irq && idex_valid && !vfetch_r
                     && !mem_stall && !mem_trap_en && !ex_trap_en;

  // Commit on the read-valid cycle of the vector fetch.
  assign clic_trap_commit = vfetch_r && dmem_valid;

  always_ff @(posedge clk) begin
    if (rst) begin
      vfetch_r          <= 1'b0;
      clic_vaddr_r      <= 32'h0;
      clic_pend_id_r    <= 4'h0;
      clic_pend_level_r <= 8'h0;
      clic_pend_pc_r    <= 32'h0;
    end else if (!vfetch_r) begin
      if (clic_accept) begin
        vfetch_r          <= 1'b1;
        clic_pend_id_r    <= clic_id;
        clic_pend_level_r <= clic_level;
        clic_pend_pc_r    <= int_resume_pc;
        clic_vaddr_r      <= csr_mtvt + {24'h0, clic_id, 2'b00};   // mtvt + id*4
      end
    end else begin
      // in VFETCH: leave when the vector read returns
      if (dmem_valid) vfetch_r <= 1'b0;
    end
  end

  assign clic_target   = dmem_rdata;
  assign clic_claim    = clic_trap_commit;
  assign clic_claim_id = clic_pend_id_r;
  assign clic_mil      = csr_mil;
  assign clic_mtvt     = csr_mtvt;

  // Pipeline squash: normal EX redirect, OR the CLIC commit (which happens while
  // full_stall is still asserted so the plain `ex_redirect && !full_stall`
  // condition would miss it).
  logic pipe_squash;
  assign pipe_squash = (ex_redirect && !full_stall) || clic_trap_commit;

  // =========================================================================
  // EX result for forwarding & writeback (picks ALU / CSR / PC4).
  // WB_MEM cannot be forwarded from EXMEM because the load-use stall
  // guarantees no dependent instruction is in EX when a load is in EXMEM.
  // =========================================================================
  logic [31:0] ex_result;
  always_comb begin
    case (idex_ctrl.wb_sel)
      WB_CSR : ex_result = csr_rdata;
      WB_PC4 : ex_result = ex_pc4;
      default: ex_result = alu_result;
    endcase
  end

  // =========================================================================
  // EX/MEM register
  // =========================================================================
  logic [31:0] exmem_pc, exmem_fwd_rs2, exmem_pc4, exmem_csr_rdata;
  // exmem_result declared above (forward-decl for slang)
  ctrl_t       exmem_ctrl;
  logic [2:0]  exmem_funct3;
  logic [4:0]  exmem_amo_op;            // funct5 of an A-extension instruction
  priv_t       exmem_priv;

  // minstret: an instruction is counted when it leaves EX without trapping.
  logic instret_inc;
  assign instret_inc = idex_valid && !full_stall && !trap_en_csr && !clic_accept;

  // Only a trap squashes the instruction leaving EX.  A jump/branch/xRET
  // redirect must still retire: flushing it here dropped the JAL/JALR link
  // register write (rv32ui jal/jalr/auipc failed on the missing link value).
  logic flush_exmem;
  assign flush_exmem = flush_ex || (trap_en_csr && !full_stall) || clic_accept;

  always_ff @(posedge clk) begin
    // wfi_stall drains EX/MEM to a bubble: the previous instruction has already
    // completed MEM the cycle WFI entered EX, so holding it live would re-fire a
    // store/load every parked cycle.  WFI itself carries no memory/reg side effect.
    if (rst || flush_exmem || wfi_stall || div_stall) begin
      exmem_pc <= 32'h0; exmem_alu_result <= 32'h0; exmem_fwd_rs2 <= 32'h0;
      exmem_rd <= 5'h0;  exmem_ctrl <= '0; exmem_pc4 <= 32'h0;
      exmem_csr_rdata <= 32'h0; exmem_valid <= 1'b0;
      exmem_funct3 <= 3'h0; exmem_reg_write <= 1'b0;
      exmem_amo_op <= 5'h0;
      exmem_priv   <= PRIV_M;
      exmem_result <= 32'h0;
    end else if (full_stall) begin
      // hold
    end else begin
      exmem_pc         <= idex_pc;
      exmem_alu_result <= alu_result;
      exmem_fwd_rs2    <= ex_fwd_rs2;
      exmem_rd         <= idex_rd;
      exmem_ctrl       <= idex_ctrl;
      exmem_pc4        <= ex_pc4;
      exmem_csr_rdata  <= csr_rdata;
      exmem_valid      <= idex_valid && !ex_trap_en;
      exmem_funct3     <= idex_funct3;
      exmem_amo_op     <= idex_instr[31:27];
      exmem_reg_write  <= idex_ctrl.reg_write;
      exmem_priv       <= csr_priv;
      exmem_result     <= ex_result;
    end
  end

  // =========================================================================
  // MEM Stage
  // =========================================================================
  logic [31:0] mem_addr;
  logic        misalign_load, misalign_store;
  assign mem_addr = exmem_alu_result;

  always_comb begin
    misalign_load  = 1'b0;
    misalign_store = 1'b0;
    if (exmem_valid) begin
      case (exmem_ctrl.mem_width)
        MW_HALF: begin
          misalign_load  = exmem_ctrl.mem_read  && mem_addr[0];
          misalign_store = exmem_ctrl.mem_write && mem_addr[0];
        end
        MW_WORD: begin
          // an AMO (read+write) reports store/AMO misaligned
          misalign_load  = exmem_ctrl.mem_read  && !exmem_ctrl.mem_write
                        && (mem_addr[1:0] != 2'b00);
          misalign_store = exmem_ctrl.mem_write && (mem_addr[1:0] != 2'b00);
        end
        default: ;
      endcase
    end
  end

  // PMP check for data access
  logic        pmp_load_ok, pmp_store_ok;
  logic [1:0]  pmp_size_log2;
  always_comb begin
    case (exmem_ctrl.mem_width)
      MW_BYTE: pmp_size_log2 = 2'd0;
      MW_HALF: pmp_size_log2 = 2'd1;
      default: pmp_size_log2 = 2'd2;
    endcase
  end

  five_sipp_es_pmp u_pmp_r (
    .pmpcfg     (pmpcfg_arr),
    .pmpaddr    (pmpaddr_arr),
    .addr       (mem_addr),
    .size_log2  (pmp_size_log2),
    .acc        (PMP_ACC_R),
    .priv       (exmem_priv),
    .allow      (pmp_load_ok)
  );
  five_sipp_es_pmp u_pmp_w (
    .pmpcfg     (pmpcfg_arr),
    .pmpaddr    (pmpaddr_arr),
    .addr       (mem_addr),
    .size_log2  (pmp_size_log2),
    .acc        (PMP_ACC_W),
    .priv       (exmem_priv),
    .allow      (pmp_store_ok)
  );

  // An AMO needs both read and write permission and reports store/AMO faults.
  logic load_fault, store_fault;
  assign load_fault  = exmem_valid && exmem_ctrl.mem_read && !exmem_ctrl.mem_write
                     && !pmp_load_ok && !misalign_load;
  assign store_fault = exmem_valid && exmem_ctrl.mem_write && !misalign_store
                     && (!pmp_store_ok || (exmem_ctrl.mem_read && !pmp_load_ok));

  always_comb begin
    if (misalign_load) begin
      mem_trap_en = 1'b1; mem_trap_cause = CAUSE_LOAD_ALIGN;
      mem_trap_tval = mem_addr; mem_trap_pc = exmem_pc;
    end else if (misalign_store) begin
      mem_trap_en = 1'b1; mem_trap_cause = CAUSE_STORE_ALIGN;
      mem_trap_tval = mem_addr; mem_trap_pc = exmem_pc;
    end else if (load_fault) begin
      mem_trap_en = 1'b1; mem_trap_cause = CAUSE_LOAD_FAULT;
      mem_trap_tval = mem_addr; mem_trap_pc = exmem_pc;
    end else if (store_fault) begin
      mem_trap_en = 1'b1; mem_trap_cause = CAUSE_STORE_FAULT;
      mem_trap_tval = mem_addr; mem_trap_pc = exmem_pc;
    end else begin
      mem_trap_en = 1'b0; mem_trap_cause = 32'h0;
      mem_trap_tval = 32'h0; mem_trap_pc = 32'h0;
    end
  end

  // -------------------------------------------------------------------------
  // A extension.  LR.W is a load that sets the reservation; SC.W stores only
  // if the reservation still covers the address (rd = 0 on success, 1 on
  // failure, and no bus access on failure); an AMO is a read phase (old value
  // latched) followed by a write phase of op(old, rs2), with rd = old value.
  // -------------------------------------------------------------------------
  logic        is_lr, is_sc, is_amo_rmw, sc_ok;
  logic        amo_wphase_r;            // AMO: 0 = read phase, 1 = write phase
  logic [31:0] amo_old_r, amo_new;
  logic        resv_valid_r;
  logic [29:0] resv_addr_r;
  assign is_lr      = exmem_ctrl.is_amo && (exmem_amo_op == 5'b00010);
  assign is_sc      = exmem_ctrl.is_amo && (exmem_amo_op == 5'b00011);
  assign is_amo_rmw = exmem_ctrl.is_amo && exmem_ctrl.mem_read && exmem_ctrl.mem_write;
  assign sc_ok      = resv_valid_r && (resv_addr_r == mem_addr[31:2]);

  always_comb begin
    case (exmem_amo_op)
      5'b00001: amo_new = exmem_fwd_rs2;                                    // SWAP
      5'b00000: amo_new = amo_old_r + exmem_fwd_rs2;                        // ADD
      5'b00100: amo_new = amo_old_r ^ exmem_fwd_rs2;                        // XOR
      5'b01100: amo_new = amo_old_r & exmem_fwd_rs2;                        // AND
      5'b01000: amo_new = amo_old_r | exmem_fwd_rs2;                        // OR
      5'b10000: amo_new = ($signed(amo_old_r) < $signed(exmem_fwd_rs2)) ? amo_old_r : exmem_fwd_rs2; // MIN
      5'b10100: amo_new = ($signed(amo_old_r) > $signed(exmem_fwd_rs2)) ? amo_old_r : exmem_fwd_rs2; // MAX
      5'b11000: amo_new = (amo_old_r < exmem_fwd_rs2) ? amo_old_r : exmem_fwd_rs2;  // MINU
      5'b11100: amo_new = (amo_old_r > exmem_fwd_rs2) ? amo_old_r : exmem_fwd_rs2;  // MAXU
      default:  amo_new = exmem_fwd_rs2;
    endcase
  end

  // This MEM-stage instruction performs a bus access (a failing SC does not).
  logic mem_access;
  assign mem_access = (exmem_ctrl.mem_read || exmem_ctrl.mem_write)
                    && exmem_valid && !mem_trap_en && !(is_sc && !sc_ok);

  // An AMO completes only when its write phase is acknowledged.
  assign mem_stall = mem_access && (!dmem_valid || (is_amo_rmw && !amo_wphase_r));

  always_ff @(posedge clk) begin
    if (rst) begin
      amo_wphase_r <= 1'b0;
      amo_old_r    <= 32'h0;
      resv_valid_r <= 1'b0;
      resv_addr_r  <= 30'h0;
    end else begin
      if (is_amo_rmw && mem_access && dmem_valid && !vfetch_r) begin
        if (!amo_wphase_r) begin
          amo_old_r    <= dmem_rdata;
          amo_wphase_r <= 1'b1;
        end else begin
          amo_wphase_r <= 1'b0;
        end
      end
      // reservation: set by a completing LR, cleared by any SC or trap
      if (trap_en_csr) begin
        resv_valid_r <= 1'b0;
      end else if (!mem_hold && exmem_valid && !mem_trap_en) begin
        if (is_lr) begin
          resv_valid_r <= 1'b1;
          resv_addr_r  <= mem_addr[31:2];
        end else if (is_sc) begin
          resv_valid_r <= 1'b0;
        end
      end
    end
  end

  logic [3:0] mem_be;
  always_comb begin
    case (exmem_ctrl.mem_width)
      MW_BYTE: mem_be = 4'b0001 << mem_addr[1:0];
      MW_HALF: mem_be = mem_addr[1] ? 4'b1100 : 4'b0011;
      MW_WORD: mem_be = 4'b1111;
      default: mem_be = 4'b1111;
    endcase
  end

  logic [31:0] mem_wdata_aligned;
  always_comb begin
    if (is_amo_rmw) mem_wdata_aligned = amo_new;
    else case (exmem_ctrl.mem_width)
      MW_BYTE: mem_wdata_aligned = {4{exmem_fwd_rs2[7:0]}};
      MW_HALF: mem_wdata_aligned = {2{exmem_fwd_rs2[15:0]}};
      default: mem_wdata_aligned = exmem_fwd_rs2;
    endcase
  end

  // During a CLIC vector fetch the FSM takes exclusive control of the data bus
  // to read the handler pointer from the vector table (mtvt + id*4).  The MEM
  // stage is frozen by full_stall, so its access is safely suspended meanwhile.
  assign dmem_addr  = vfetch_r ? clic_vaddr_r        : mem_addr;
  assign dmem_wdata = mem_wdata_aligned;
  assign dmem_be    = vfetch_r ? 4'b1111             : mem_be;
  assign dmem_we    = vfetch_r ? 1'b0
                    : (exmem_ctrl.mem_write && mem_access && (!is_amo_rmw || amo_wphase_r));
  assign dmem_re    = vfetch_r ? 1'b1
                    : (exmem_ctrl.mem_read  && mem_access && (!is_amo_rmw || !amo_wphase_r));

  // =========================================================================
  // MEM/WB register
  // =========================================================================
  logic [31:0] memwb_pc, memwb_alu_result, memwb_mem_rdata_raw, memwb_pc4, memwb_csr_rdata;
  ctrl_t       memwb_ctrl;
  logic [2:0]  memwb_funct3;
  logic [1:0]  memwb_addr_lsb;

  always_ff @(posedge clk) begin
    if (rst) begin
      memwb_pc <= 32'h0; memwb_alu_result <= 32'h0;
      memwb_mem_rdata_raw <= 32'h0; memwb_rd <= 5'h0;
      memwb_ctrl <= '0; memwb_pc4 <= 32'h0; memwb_csr_rdata <= 32'h0;
      memwb_valid <= 1'b0; memwb_funct3 <= 3'h0;
      memwb_addr_lsb <= 2'h0; memwb_reg_write <= 1'b0;
    end else if (mem_hold) begin
      if (dmem_valid && exmem_ctrl.mem_read)
        memwb_mem_rdata_raw <= dmem_rdata;
    end else begin
      memwb_pc            <= exmem_pc;
      memwb_alu_result    <= exmem_alu_result;
      memwb_mem_rdata_raw <= is_amo_rmw ? amo_old_r
                           : is_sc      ? {31'h0, !sc_ok}
                           :              dmem_rdata;
      memwb_rd            <= exmem_rd;
      memwb_ctrl          <= exmem_ctrl;
      memwb_pc4           <= exmem_pc4;
      memwb_csr_rdata     <= exmem_csr_rdata;
      memwb_valid         <= exmem_valid && !mem_trap_en;
      memwb_funct3        <= exmem_funct3;
      memwb_addr_lsb      <= mem_addr[1:0];
      memwb_reg_write     <= exmem_ctrl.reg_write && !mem_trap_en;
    end
  end

  // =========================================================================
  // WB Stage
  // =========================================================================
  logic [31:0] mem_rdata_ext;
  logic [7:0]  mem_byte;
  logic [15:0] mem_half;

  always_comb begin
    case (memwb_addr_lsb)
      2'b00: mem_byte = memwb_mem_rdata_raw[ 7: 0];
      2'b01: mem_byte = memwb_mem_rdata_raw[15: 8];
      2'b10: mem_byte = memwb_mem_rdata_raw[23:16];
      2'b11: mem_byte = memwb_mem_rdata_raw[31:24];
      default: mem_byte = 8'h0;
    endcase
    mem_half = memwb_addr_lsb[1] ? memwb_mem_rdata_raw[31:16]
                                  : memwb_mem_rdata_raw[15: 0];
    case (memwb_ctrl.mem_width)
      MW_BYTE: mem_rdata_ext = memwb_ctrl.mem_signed ? {{24{mem_byte[7]}},  mem_byte}
                                                     : {24'h0, mem_byte};
      MW_HALF: mem_rdata_ext = memwb_ctrl.mem_signed ? {{16{mem_half[15]}}, mem_half}
                                                     : {16'h0, mem_half};
      default: mem_rdata_ext = memwb_mem_rdata_raw;
    endcase
  end

  always_comb begin
    case (memwb_ctrl.wb_sel)
      WB_MEM : memwb_result = mem_rdata_ext;
      WB_PC4 : memwb_result = memwb_pc4;
      WB_CSR : memwb_result = memwb_csr_rdata;
      default: memwb_result = memwb_alu_result;
    endcase
  end

  assign wb_wdata  = memwb_result;
  assign wb_rd     = memwb_rd;
  assign wb_reg_we = memwb_valid && memwb_reg_write && (memwb_rd != 5'h0);

  // =========================================================================
  // HALTED — fired when ECALL/EBREAK/illegal trap hits with tvec==0 (no handler)
  // =========================================================================
  always_ff @(posedge clk) begin
    if (rst) halted <= 1'b0;
    else if (trap_en_csr && (csr_tvec == 32'h0)) halted <= 1'b1;
  end

endmodule

`default_nettype wire
