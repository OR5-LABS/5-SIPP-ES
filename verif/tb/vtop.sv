// Verification top: 5-SIPP-ES with its memory ports, interrupts and RVFI trace exposed.
// The memory and devices are modelled in vtop.cpp.
module vtop #(
  parameter logic [31:0] RESET_PC = 32'h8000_0000
)(
  input  wire        clk, rst,
  output wire [31:0] imem_addr, output wire imem_en, input wire [31:0] imem_rdata,
  output wire [31:0] dmem_addr, output wire dmem_re, dmem_we, output wire [3:0] dmem_be,
  output wire [31:0] dmem_wdata, input wire [31:0] dmem_rdata,
  input  wire        irq_timer, irq_soft, irq_ext, irq_sext,
  output wire        rvfi_valid, rvfi_trap, rvfi_intr,
  output wire [31:0] rvfi_insn, rvfi_pc_rdata, rvfi_pc_wdata, rvfi_rd_wdata,
  output wire [4:0]  rvfi_rd_addr, output wire [1:0] rvfi_mode,
  output wire [31:0] rvfi_mem_addr, rvfi_mem_wdata, rvfi_mem_rdata,
  output wire [3:0]  rvfi_mem_rmask, rvfi_mem_wmask
);
  wire rd_we; wire [4:0] rd;
  // Instruction memory is read every cycle; the data phase has no wait states here.
  // (verif/lockstep covers wait states.) The CLIC interface is idle.
  assign imem_en = 1'b1;
  five_sipp_es_core #(.RESET_ADDR(RESET_PC)) u_core (
    .clk, .rst, .imem_addr, .imem_rdata, .dmem_addr, .dmem_wdata, .dmem_be, .dmem_we, .dmem_re, .dmem_rdata,
    .dmem_valid(1'b1), .mtip(irq_timer), .msip(irq_soft), .meip(irq_ext), .seip(irq_sext),
    .clic_irq(1'b0), .clic_id(4'd0), .clic_level(8'd0), .clic_mil(), .clic_mtvt(), .clic_claim(), .clic_claim_id(),
    .retire_valid(rvfi_valid), .retire_pc(rvfi_pc_rdata), .retire_instr(rvfi_insn), .retire_rd_we(rd_we),
    .retire_rd(rd), .retire_rd_val(rvfi_rd_wdata), .halted());
  // The core has no RVFI port: only its retirement trace is shown. Trapping instructions
  // do not retire, and next PC, privilege and memory fields are not reported.
  assign rvfi_rd_addr = rd_we ? rd : 5'd0;
  assign rvfi_trap = 1'b0, rvfi_intr = 1'b0, rvfi_mode = 2'b00, rvfi_pc_wdata = 32'd0;
  assign rvfi_mem_addr = 32'd0, rvfi_mem_wdata = 32'd0, rvfi_mem_rdata = 32'd0, rvfi_mem_rmask = 4'd0, rvfi_mem_wmask = 4'd0;
endmodule
