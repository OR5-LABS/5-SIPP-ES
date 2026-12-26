// Lockstep DUT: the core with synchronous memories, observable retirement, stores and traps.
// rdy inserts wait states in the data phase. Memory is writable everywhere, so programs can
// modify their own code.
module dut(input wire clk, input wire rst, input wire mtip, msip, seip, input wire clic_irq, input wire [3:0] clic_id, input wire [7:0] clic_level, input wire rdy,
  output wire rv, output wire [31:0] rpc, output wire rwe, output wire [4:0] rrd, output wire [31:0] rval,
  output logic wv, output logic [31:0] wa, wd, output logic [3:0] wb, output wire claim, output wire [7:0] mil, output wire [31:0] mcause, scause, output wire halted,
  output logic tev, output logic [31:0] tca, tpc, ttv);
  wire [31:0] ia, da, dw; wire dre, dwe; wire [3:0] dbe;
  logic [31:0] mem [0:65535] /*verilator public_flat_rw*/;
  logic [31:0] ir, q;
  always_ff @(posedge clk) begin
    ir <= mem[ia[17:2]]; if (dre) q <= mem[da[17:2]]; else if (dwe) q <= 32'hBAD0_BAD0;
    if (dwe && !rst) for (int i=0;i<4;i++) if (dbe[i]) mem[da[17:2]][8*i+:8] <= dw[8*i+:8];
    wv <= dwe && !rst; wa <= {da[31:2],2'b0}; wd <= dw; wb <= dbe;
  end
  five_sipp_es_core c(.clk,.rst,.imem_addr(ia),.imem_rdata(ir),.dmem_addr(da),.dmem_wdata(dw),.dmem_be(dbe),.dmem_we(dwe),.dmem_re(dre),.dmem_rdata(rdy ? q : 32'hDEAD_BEEF),.dmem_valid(rdy),
   .mtip,.msip,.meip(1'b0),.seip,.clic_irq,.clic_id,.clic_level,.clic_mil(mil),.clic_mtvt(),.clic_claim(claim),.clic_claim_id(),
   .retire_valid(rv),.retire_pc(rpc),.retire_instr(),.retire_rd_we(rwe),.retire_rd(rrd),.retire_rd_val(rval),.halted);
  // trap events, delayed so that everything older has retired (EX trap at n, older retires at n+1)
  logic e1; logic [31:0] c1,p1,v1;
  always_ff @(posedge clk) begin e1<=c.trap_en_csr&&!rst; c1<=c.trap_cause_csr; p1<=c.idex_pc; v1<=c.trap_tval_csr; tev<=e1&&!rst; tca<=c1; tpc<=p1; ttv<=v1; end
  assign mcause = c.u_csr.mcause_r; assign scause = c.u_csr.scause_r;
endmodule
