// ============================================================================
// tb_five_sipp_es_arch.sv -- architectural compliance testbench for 5-SIPP-ES.
//
//   sim/tb_five_sipp_es_arch +IMEM=<hex> +SIGNATURE=<sig_out> \
//                            +SIG_BEGIN=0x... +SIG_END=0x...
//
// Instantiates five_sipp_es_core directly on a flat 2 MB RAM at 0x0000_0000
// (reset PC 0x0000_0000; code, data and signature share it). The RAM follows
// the SoC's BRAM timing (asynchronous instruction read, one-cycle data
// acknowledge: dmem_valid = (re|we) & ~dmem_valid, registered read data).
// The five_sipp_es_soc IRAM is only 64 KB, too small for the larger
// riscv-arch-test images (branch/jal tests are 0.2-1.7 MB).
// A store to 0x2000_0000 (tohost) ends the run: 1 = PASS. The words in
// [SIG_BEGIN, SIG_END) are then written to the signature file.
// ============================================================================
`timescale 1ns/1ps

module tb_five_sipp_es_arch;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  logic rst;

  localparam int MEM_WORDS = 524288;          // 2 MB
  localparam [31:0] TOHOST = 32'h2000_0000;

  logic [31:0] mem [0:MEM_WORDS-1];

  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we, dmem_valid;
  logic [3:0]  dmem_be;
  logic        halted;

  wire in_mem = (dmem_addr < MEM_WORDS*4);
  wire [$clog2(MEM_WORDS)-1:0] mem_idx    = dmem_addr[$clog2(MEM_WORDS)+1:2];
  wire [$clog2(MEM_WORDS)-1:0] ifetch_idx = imem_addr[$clog2(MEM_WORDS)+1:2];
  wire is_tohost = (dmem_addr == TOHOST);

  assign imem_rdata = (imem_addr < MEM_WORDS*4) ? mem[ifetch_idx] : 32'h0;

  // data port: one-cycle acknowledge for RAM, immediate for everything else
  logic        ram_valid;
  logic [31:0] ram_rdata;
  always_ff @(posedge clk) begin
    if (rst) ram_valid <= 1'b0;
    else     ram_valid <= in_mem && (dmem_re | dmem_we) && !ram_valid;
    if (dmem_re && in_mem) ram_rdata <= mem[mem_idx];
  end
  assign dmem_valid = in_mem ? ram_valid : 1'b1;
  assign dmem_rdata = in_mem ? ram_rdata : 32'h0;

  wire [31:0] cur_mem = mem[mem_idx];
  wire [31:0] merged_mem = {
    dmem_be[3] ? dmem_wdata[31:24] : cur_mem[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur_mem[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur_mem[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur_mem[7:0]
  };

  logic        tohost_we;
  logic [31:0] tohost_val;
  always_ff @(posedge clk) begin
    tohost_we <= 1'b0;
    if (dmem_we && dmem_valid) begin
      if (is_tohost) begin
        tohost_val <= dmem_wdata;
        tohost_we  <= 1'b1;
      end else if (in_mem) begin
        mem[mem_idx] <= merged_mem;
      end
    end
  end

  five_sipp_es_core #(.RESET_ADDR(32'h0000_0000)) u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
    .dmem_be(dmem_be), .dmem_we(dmem_we), .dmem_re(dmem_re),
    .dmem_rdata(dmem_rdata), .dmem_valid(dmem_valid),
    .mtip(1'b0), .msip(1'b0), .meip(1'b0), .seip(1'b0),
    .clic_irq(1'b0), .clic_id(4'd0), .clic_level(8'd0),
    .clic_mil(), .clic_mtvt(),
    .clic_claim(), .clic_claim_id(),
    .halted(halted)
  );

  string imem_file, sig_file;
  integer sig_begin = 0, sig_end = 0;
  integer sig_fd;
  integer i, cycle = 0;
  integer max_cycles = 20000000;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin
      $display("FATAL: no +IMEM=<file> given");
      $finish;
    end
    if ($value$plusargs("MAXCYCLES=%d", max_cycles)) ;
    for (i = 0; i < MEM_WORDS; i = i + 1) mem[i] = 32'h0000_0013; // NOP fill
    $readmemh(imem_file, mem);
    rst = 1'b1;
    repeat (4) @(posedge clk);
    rst = 1'b0;
  end

  task automatic dump_signature;
    if ($value$plusargs("SIGNATURE=%s", sig_file) &&
        $value$plusargs("SIG_BEGIN=0x%x", sig_begin) &&
        $value$plusargs("SIG_END=0x%x", sig_end)) begin
      sig_fd = $fopen(sig_file, "w");
      if (sig_fd) begin
        for (integer a = sig_begin; a < sig_end; a = a + 4)
          $fdisplay(sig_fd, "%08x", mem[a >> 2]);
        $fclose(sig_fd);
      end else begin
        $display("ERROR: could not open signature file: %s", sig_file);
      end
    end
  endtask

  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;

    if (tohost_we) begin
      dump_signature();
      if (tohost_val == 32'd1) $display("RESULT: PASS");
      else                     $display("RESULT: FAIL code=%0d", tohost_val);
      $finish;
    end

    if (halted) begin
      dump_signature();
      $display("RESULT: FAIL core halted (trap with mtvec == 0)");
      $finish;
    end

    if (cycle > max_cycles) begin
      dump_signature();
      $display("RESULT: FAIL timeout");
      $finish;
    end
  end
endmodule
