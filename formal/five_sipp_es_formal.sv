// formal/five_sipp_es_formal.sv — Formal SVA verification harness for 5-SIPP-ES RV32IMAC core
`default_nettype none

module five_sipp_es_formal (
  input  logic        clk,
  input  logic        rst,
  input  logic [31:0] imem_rdata,
  input  logic [31:0] dmem_rdata,
  input  logic        dmem_valid,
  input  logic        mtip,
  input  logic        msip,
  input  logic        meip,
  input  logic        seip,
  input  logic        clic_irq,
  input  logic [3:0]  clic_id,
  input  logic [7:0]  clic_level
);

  logic [31:0] imem_addr;
  logic [31:0] dmem_addr;
  logic [31:0] dmem_wdata;
  logic [3:0]  dmem_be;
  logic        dmem_we;
  logic        dmem_re;
  logic [7:0]  clic_mil;
  logic [31:0] clic_mtvt;
  logic        clic_claim;
  logic [3:0]  clic_claim_id;
  logic        halted;

  five_sipp_es_core #(
    .RESET_ADDR(32'h0000_0000)
  ) dut (
    .clk          (clk),
    .rst          (rst),
    .imem_addr    (imem_addr),
    .imem_rdata   (imem_rdata),
    .dmem_addr    (dmem_addr),
    .dmem_wdata   (dmem_wdata),
    .dmem_be      (dmem_be),
    .dmem_we      (dmem_we),
    .dmem_re      (dmem_re),
    .dmem_rdata   (dmem_rdata),
    .dmem_valid   (dmem_valid),
    .mtip         (mtip),
    .msip         (msip),
    .meip         (meip),
    .seip         (seip),
    .clic_irq     (clic_irq),
    .clic_id      (clic_id),
    .clic_level   (clic_level),
    .clic_mil     (clic_mil),
    .clic_mtvt    (clic_mtvt),
    .clic_claim   (clic_claim),
    .clic_claim_id(clic_claim_id),
    .halted       (halted)
  );

  always_ff @(posedge clk) begin
    if (rst) begin
      assume (!clic_irq);
      assume (!mtip && !msip && !meip && !seip);
    end else begin
      // Assert x0 invariant: register zero remains 0
      assert (dut.u_regfile.regs[0] == 32'h0);
      // Data memory byte enable only asserted when reading or writing
      if (!dmem_re && !dmem_we) begin
        assert (dmem_be == 4'b0000);
      end
    end
  end

endmodule
