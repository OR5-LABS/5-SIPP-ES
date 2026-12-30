// 5-SIPP-ES with memories; every architectural state that the comparison needs is an output. Trapping
// instructions are not in the core's retirement trace, so the events are taken where an instruction leaves EX and
// follow it to WB. The CLIC-style controller is idle, seip is low (software raises SEIP through mip).
module dut (
  input wire clk, rst, rdy, input wire [2:0] irq,      // rdy = 0 extends the data phase; external, software, timer
  output wire rv, output wire [31:0] rpc, rin, output wire rwe, output wire [4:0] rrd, output wire [31:0] rval,
  output wire rtrap, rirq, rirq2, output wire [2:0] rmip, rimip, rimip1, rhigh,   // rirq2: two interrupts before this instruction, rimip1: lines at the first
  output logic wv, output logic [31:0] wa, wd, output logic [3:0] wb,
  output wire [1:0] c_prv, output wire [31:0] c_mstatus, c_mie, c_mtvec, c_mscratch, c_mepc, c_mcause, c_mtval,
  output wire [2:0] c_mseccfg, output wire [63:0] c_pmpcfg, output wire [31:0] c_pmpaddr [0:7], output wire [31:0] c_x [0:9]);
  wire [31:0] ia, da, dw; wire dre, dwe; wire [3:0] dbe; logic [31:0] ir, dr;
  logic [31:0] mem [0:65535] /*verilator public_flat_rw*/;
  always_ff @(posedge clk) begin
    ir <= mem[ia[17:2]]; if (dre) dr <= mem[da[17:2]]; else if (dwe) dr <= 32'hBAD0_BAD0;
    if (dwe && !rst) for (int i = 0; i < 4; i++) if (dbe[i]) mem[da[17:2]][8*i +: 8] <= dw[8*i +: 8];
    wv <= dwe && !rst; wa <= {da[31:2], 2'b0}; wd <= dw; wb <= dbe;
  end
  wire mrwe; wire [4:0] mrd; wire [31:0] mval;
  five_sipp_es_core c (.clk, .rst, .imem_addr(ia), .imem_rdata(ir), .dmem_addr(da), .dmem_wdata(dw), .dmem_be(dbe), .dmem_we(dwe), .dmem_re(dre),
    .dmem_rdata(rdy ? dr : 32'hDEAD_BEEF), .dmem_valid(rdy), .mtip(irq[0]), .msip(irq[1]), .meip(irq[2]), .seip(1'b0),
    .clic_irq(1'b0), .clic_id(4'd0), .clic_level(8'd0), .clic_mil(), .clic_mtvt(), .clic_claim(), .clic_claim_id(),
    .retire_valid(), .retire_pc(), .retire_instr(), .retire_rd_we(mrwe), .retire_rd(mrd), .retire_rd_val(mval), .halted());
  typedef struct packed { logic trap, irqb, irqb2; logic [2:0] mip, imip, imip1, high; logic [31:0] pc, raw; logic [1:0] prv; logic [31:0] mstatus, mie, mtvec, mscratch, mepc, mcause, mtval;
                          logic [63:0] cfg; logic [255:0] adr; logic [319:0] x; } st_t;
  st_t live, in_mem, in_wb; logic mv, wv_; logic pend, pend2; logic [2:0] pmip, pmip1, high;
  wire tr = c.trap_en_csr, exc = tr && !c.trap_cause_csr[31], go = c.ex_go || exc;
  always_comb begin
    live.trap = exc; live.irqb = pend; live.irqb2 = pend2; live.mip = irq; live.imip = pmip; live.imip1 = pmip1; live.high = high & irq; live.pc = c.idex_pc; live.raw = c.idex_raw;
    live.prv = c.u_csr.priv_r; live.mstatus = c.u_csr.mstatus_r; live.mie = c.u_csr.mie_r; live.mtvec = c.u_csr.mtvec_r; live.mscratch = c.u_csr.mscratch_r;
    live.mepc = c.u_csr.mepc_r; live.mcause = c.u_csr.mcause_r; live.mtval = c.u_csr.mtval_r;
    for (int i = 0; i < 8; i++) begin live.cfg[8*i +: 8] = c.u_csr.pmpcfg_r[i]; live.adr[32*i +: 32] = c.u_csr.pmpaddr_r[i]; end
    live.x = {32'(c.u_csr.mip_sw_r & 32'h222), 29'd0, c.u_csr.scounteren_r, 29'd0, c.u_csr.mcounteren_r, c.u_csr.mideleg_r, c.u_csr.medeleg_r,
              c.u_csr.sscratch_r, c.u_csr.stvec_r, c.u_csr.stval_r, c.u_csr.scause_r, c.u_csr.sepc_r};
  end
  always_ff @(posedge clk) begin
    if (rst) begin mv <= 1'b0; wv_ <= 1'b0; pend <= 1'b0; pend2 <= 1'b0; end
    else begin
      if (!c.mem_stall) begin mv <= go; in_wb <= in_mem; end
      wv_ <= mv && !c.mem_stall;
      // an interrupt to S-mode can be followed by one to M-mode before the first instruction of the handler
      if (tr && c.trap_cause_csr[31]) begin pend <= 1'b1; pmip <= irq; pend2 <= pend; pmip1 <= pmip; end else if (go) begin pend <= 1'b0; pend2 <= 1'b0; end
    end
    if (go) in_mem <= live;
    high <= go ? irq : high & irq;
  end
  assign rv = wv_; assign rpc = in_wb.pc; assign rin = in_wb.raw; assign rwe = mrwe && !in_wb.trap; assign rrd = mrd; assign rval = mval;
  assign rtrap = in_wb.trap; assign rirq = in_wb.irqb; assign rmip = in_wb.mip; assign rimip = in_wb.imip; assign rirq2 = in_wb.irqb2; assign rimip1 = in_wb.imip1; assign rhigh = in_wb.high;
  assign c_prv = in_wb.prv; assign c_mstatus = in_wb.mstatus; assign c_mie = in_wb.mie; assign c_mtvec = in_wb.mtvec; assign c_mscratch = in_wb.mscratch;
  assign c_mepc = in_wb.mepc; assign c_mcause = in_wb.mcause; assign c_mtval = in_wb.mtval; assign c_mseccfg = 3'd0; assign c_pmpcfg = in_wb.cfg;
  for (genvar i = 0; i < 8; i++) assign c_pmpaddr[i] = in_wb.adr[32*i +: 32];
  for (genvar i = 0; i < 10; i++) assign c_x[i] = in_wb.x[32*i +: 32];
endmodule
