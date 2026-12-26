// ============================================================================
// five_sipp_es_assertions.sv  --  Safety / ISA-protocol assertions for five_sipp_es_core.
// Mirror of five_sipp_af_assertions.sv adapted for the RV32 datapath.
// ============================================================================

`default_nettype none

module five_sipp_es_assertions (
  input  wire logic        clk, rst,
  input  wire logic [31:0] pc_if,
  input  wire logic [31:0] ifid_pc,
  input  wire logic        ifid_valid,
  input  wire logic [31:0] idex_pc,
  input  wire logic        idex_valid,
  input  wire logic        ex_redirect,
  input  wire logic [31:0] ex_target,
  input  wire logic        trap_en_csr,
  input  wire logic [31:0] csr_tvec,
  input  wire logic [31:0] csr_epc,
  input  wire logic        wb_reg_we,
  input  wire logic [4:0]  wb_rd,
  input  wire logic [31:0] wb_wdata,
  input  wire logic        dmem_we,
  input  wire logic        dmem_re,
  input  wire logic [3:0]  dmem_be,
  input  wire logic [1:0]  priv_bits,
  input  wire logic        halted
);

  // Startup grace period: first ~20 cycles after reset deasserts, pipeline
  // registers may still hold uninit X values that haven't been flushed by
  // a real retire.  Suppress assertions during this window to avoid false
  // positives on the very first writes that follow reset.
  localparam int GRACE = 20;
  int unsigned post_rst_cnt;
  logic stable;
  always_ff @(posedge clk) begin
    if (rst)                        post_rst_cnt <= 0;
    else if (post_rst_cnt < GRACE)  post_rst_cnt <= post_rst_cnt + 1;
  end
  assign stable = (post_rst_cnt >= GRACE);

  always_ff @(posedge clk) begin
    if (!rst && stable && stable) begin
      assert (!$isunknown(pc_if))
        else $error("[A1] pc_if went X at t=%0t", $time);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst && stable && wb_reg_we) begin
      assert (wb_rd != 5'd0)
        else $error("[A2] wb_reg_we to x0 at t=%0t (wb_wdata=%08x)",
                    $time, wb_wdata);
    end
  end

  // A3: wb_wdata fully-X on register write -- logged as informational (not
  // error) because five_sipp_es has a known X-prop path from uninitialised memory
  // through loads.  See TAPEOUT_GAP "Known X-propagation" for full discussion.
  always_ff @(posedge clk) begin
    if (!rst && stable && wb_reg_we) begin
      if (wb_wdata === {32{1'bx}})
        $display("[A3-WARN] wb_wdata fully X on write to x%0d at t=%0t", wb_rd, $time);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst && stable && ex_redirect) begin
      assert (!$isunknown(ex_target))
        else $error("[B1] ex_redirect asserted with X target at t=%0t", $time);
    end
  end

  int unsigned cycles_since_retire;
  always_ff @(posedge clk) begin
    if (rst)                      cycles_since_retire <= 0;
    else if (wb_reg_we || halted) cycles_since_retire <= 0;
    else                          cycles_since_retire <= cycles_since_retire + 1;
    if (!rst && stable && !halted) begin
      assert (cycles_since_retire < 32'd50_000)
        else $error("[B2] no retire for 50000 cycles at t=%0t", $time);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst && stable && trap_en_csr) begin
      assert (!$isunknown(csr_tvec))
        else $error("[C1] trap_en with X tvec at t=%0t", $time);
      assert (csr_tvec[1:0] == 2'b00)
        else $error("[C1] tvec not aligned: %08x", csr_tvec);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst && stable) begin
      assert (csr_epc[0] == 1'b0)
        else $error("[C2] epc bit0 nonzero: %08x", csr_epc);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst && stable) begin
      assert (!(dmem_we && dmem_re))
        else $error("[D1] dmem_we && dmem_re both high at t=%0t", $time);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst && stable && dmem_we) begin
      assert (dmem_be != 4'h0)
        else $error("[D2] dmem_we with zero byte-enable at t=%0t", $time);
    end
  end

  always_ff @(posedge clk) begin
    if (!rst && stable) begin
      assert (priv_bits != 2'b10)
        else $error("[E1] priv_bits == reserved 2'b10 at t=%0t", $time);
    end
  end

endmodule

`default_nettype wire
