// ============================================================================
// tb_five_sipp_es.sv — Self-checking testbench for five_sipp_es_soc
// Run:  vvp tb_five_sipp_es +IMEM=programs/build/smoke.hex
// Pass criterion:
//   - tohost write with value == 1, OR core halted with tohost == 0 and PC=halt
//   FAIL if tohost write with value != 1, or simulation times out without halt.
// ============================================================================

`timescale 1ns/1ps

module tb_five_sipp_es;

  // 100 MHz clock
  logic clk = 1'b0;
  always #5 clk = ~clk;

  logic       rst;
  logic [7:0] leds;
  logic [31:0] tohost;
  logic        tohost_we;
  logic        halted;

  // Serial pins -- drive rx to idle (high), capture tx but don't check.
  logic serial_tx;
  logic serial_rx;
  assign serial_rx = 1'b1;
  logic [7:0] gpio_out, gpio_dir;
  logic       spi_loop;

  // Sim UART: pick CLK_HZ == BAUD so BAUD_DIV_RST = 1 (TX shifts in ~10 cycles).
  five_sipp_es_assertions u_assert (
    .clk        (clk),
    .rst        (rst),
    .pc_if      (dut.u_core.pc_if),
    .ifid_pc    (dut.u_core.ifid_pc),
    .ifid_valid (dut.u_core.ifid_valid),
    .idex_pc    (dut.u_core.idex_pc),
    .idex_valid (dut.u_core.idex_valid),
    .ex_redirect(dut.u_core.ex_redirect),
    .ex_target  (dut.u_core.ex_target),
    .trap_en_csr(dut.u_core.trap_en_csr),
    .csr_tvec   (dut.u_core.csr_tvec),
    .csr_epc    (dut.u_core.csr_epc),
    .wb_reg_we  (dut.u_core.wb_reg_we),
    .wb_rd      (dut.u_core.wb_rd),
    .wb_wdata   (dut.u_core.wb_wdata),
    .dmem_we    (dut.u_core.dmem_we),
    .dmem_re    (dut.u_core.dmem_re),
    .dmem_be    (dut.u_core.dmem_be),
    .priv_bits  (dut.u_core.csr_priv),
    .halted     (halted)
  );

  five_sipp_es_soc #(.CLK_HZ(115_200), .UART_BAUD(115_200)) dut (
    .clk(clk), .rst(rst),
    .leds(leds),
    .tohost(tohost), .tohost_we(tohost_we),
    .halted_o(halted),
    .serial_tx(serial_tx),
    .serial_rx(serial_rx),
    .gpio_out(gpio_out), .gpio_dir(gpio_dir), .gpio_in(gpio_out),   // loopback for the self-tests
    .spi_sck(), .spi_mosi(spi_loop), .spi_cs_n(), .spi_miso(spi_loop),
    .pwm_out()
  );

  // VCD dump (skip with +NOVCD, for faster runs)
  initial begin
    if (!$test$plusargs("NOVCD")) begin
      $dumpfile("tb_five_sipp_es.vcd");
      $dumpvars(0, tb_five_sipp_es);
    end
  end

  // Load IMEM
  string imem_file;
  initial begin
    if ($value$plusargs("IMEM=%s", imem_file)) begin
      $display("[TB] Loading IMEM from: %s", imem_file);
      $readmemh(imem_file, dut.u_iram.mem);
    end else begin
      $display("[TB] No +IMEM plusarg. IMEM is zeroed.");
    end
  end

  // Reset
  initial begin
    rst = 1'b1;
    repeat (10) @(posedge clk);
    @(negedge clk);
    rst = 1'b0;
    $display("[TB] Reset released at %0t ns", $time);
  end

  // Optional PC tracing (enable with +TRACE)
  int trace_on;
  initial trace_on = $value$plusargs("TRACE=%d", trace_on);

  // --------------------------------------------------------------------------
  // Optional signature dump, optional debug aid.  With
  //   +SIGDUMP=<file> +SIGBEGIN=<hex> +SIGEND=<hex>
  // the words of IRAM in [SIGBEGIN, SIGEND) are written to <file>, one 32-bit
  // hex word per line, when the run ends.  Without +SIGDUMP nothing happens,
  // so every other testbench run is unaffected.
  // --------------------------------------------------------------------------
  string sig_file;
  int    sig_begin, sig_end;
  task dump_signature;
    integer fd, a;
    begin
      if ($value$plusargs("SIGDUMP=%s", sig_file)) begin
        sig_begin = 0;
        sig_end   = 0;
        if (!$value$plusargs("SIGBEGIN=%h", sig_begin)) sig_begin = 0;
        if (!$value$plusargs("SIGEND=%h",   sig_end))   sig_end   = 0;
        fd = $fopen(sig_file, "w");
        if (fd == 0) begin
          $display("[TB] cannot open signature dump file %s", sig_file);
        end else begin
          for (a = sig_begin; a < sig_end; a = a + 4)
            $fdisplay(fd, "%08x", dut.u_iram.mem[a[15:2]]);
          $fclose(fd);
          $display("[TB] signature dumped: %0d words from 0x%08x", (sig_end - sig_begin) / 4, sig_begin);
        end
      end
    end
  endtask

  // Main run loop — watch tohost / halted / timeout
  // Cycle budget: 50_000 by default, override with +MAXCYC=<n>.
  int cycle_count;
  int max_cycles;
  initial begin
    cycle_count = 0;
    if (!$value$plusargs("MAXCYC=%d", max_cycles)) max_cycles = 50_000;
    @(negedge rst);
    while (cycle_count < max_cycles) begin
      @(posedge clk);
      cycle_count = cycle_count + 1;
      if (trace_on && cycle_count < 200) begin
        $display("[T%0d] PC_IF=%08x IFID_PC=%08x IFID_INSTR=%08x IDEX_PC=%08x IDEX_INSTR=%08x  priv=%b wb_we=%b wb_rd=%0d wb_wdata=%08x trap_en=%b cause=%08x",
          cycle_count,
          dut.u_core.pc_if,
          dut.u_core.ifid_pc, dut.u_core.ifid_instr,
          dut.u_core.idex_pc, dut.u_core.idex_instr,
          dut.u_core.csr_priv,
          dut.u_core.wb_reg_we, dut.u_core.wb_rd, dut.u_core.wb_wdata,
          dut.u_core.trap_en_csr, dut.u_core.trap_cause_csr);
      end
      if (tohost_we) begin
        $display("[TB] tohost write: 0x%08x  at cycle %0d", tohost, cycle_count);
        if (tohost == 32'h1) begin
          $display("[TB] PASS — tohost == 1");
        end else begin
          $display("[TB] FAIL — tohost == 0x%08x (expected 1)", tohost);
        end
        dump_signature();
        $finish;
      end
      if (halted) begin
        $display("[TB] Core HALTED (PC reached an unhandled trap) at cycle %0d",
                 cycle_count);
        $display("[TB] FAIL — halt without successful tohost handshake");
        dump_signature();
        $finish;
      end
    end
    $display("[TB] FAIL — timeout after %0d cycles", cycle_count);
    dump_signature();
    $finish;
  end

endmodule
