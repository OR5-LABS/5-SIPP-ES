// ============================================================================
// five_sipp_es_soc.sv — 5-SIPP-ES SoC top-level
//
// Memory map:
//   0x0000_0000 - 0x0000_FFFF : IRAM (64 KB, port A = ifetch, port B = data)
//   0x0200_0000 - 0x0200_FFFF : CLINT
//   0x0300_0000 - 0x0300_0BFF : CLIC-style controller
//   0x0C00_0000 - 0x0CFF_FFFF : PLIC
//   0x1000_0000               : UART (low 16 bytes)
//   0x1100_0000               : GPIO  (OUT/IN/DIR/SET/CLR/TGL)
//   0x1200_0000               : PWM / general timer (prescaler+period+compare)
//   0x1300_0000               : WDT   (watchdog: kick / timeout)
//   0x1400_0000               : SPI master (mode 0)
//   0x2000_0000               : Tohost (write-only: tb watches for halt code)
//   0x2000_1000               : LED register
//   0x2000_2000               : Software interrupt inject (PLIC sources 3-5)
//   0x3000_0000 - 0x3000_0FFF : Keccak-f[1600] accelerator
//   0x3000_1000 - 0x3000_100F : PRNG (deterministic LFSR for simulation)
//   0x8000_0000 - 0x8000_FFFF : DRAM (64 KB)
//
// The "tohost" word at 0x2000_0000 is the standard riscv-tests handshake: when
// SW writes a value with bit 0 set, the testbench treats it as
// (success if value==1, fail otherwise).
// ============================================================================

`default_nettype none

module five_sipp_es_soc #(
  parameter int CLK_HZ     = 50_000_000,
  parameter int UART_BAUD  = 115_200,
  parameter int IRAM_WORDS = 16384,   // 64 KB
  parameter int DRAM_WORDS = 16384,   // 64 KB
  parameter     MEMFILE    = ""       // optional firmware image for FPGA IRAM
)(
  input  wire logic        clk, rst,
  output logic [7:0]  leds,
  output logic [31:0] tohost,
  output logic        tohost_we,
  output logic        halted_o,
  // Real serial pins -- exposed for FPGA tops.  Tie rx high in TB.
  output logic        serial_tx,
  input  wire logic        serial_rx,
  // Peripheral pins.  gpio_dir[i] = 1 means gpio_out[i] should drive the pad.
  output logic [7:0]  gpio_out, gpio_dir,
  input  wire logic [7:0]  gpio_in,
  output logic        spi_sck, spi_mosi, spi_cs_n,
  input  wire logic        spi_miso,
  output logic        pwm_out
);

  import five_sipp_es_pkg::*;

  // The watchdog can reset the whole SoC (its registers included); memory contents survive.
  logic wdt_rst_req, wdt_rst_q, sys_rst;
  always_ff @(posedge clk) wdt_rst_q <= wdt_rst_req && !rst;
  assign sys_rst = rst || wdt_rst_q;

  // Core <-> mem buses
  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic [3:0]  dmem_be;
  logic        dmem_we, dmem_re;

  // The core drives an address phase (ap_*) and samples the data one clock later.
  // The RAMs take the address phase directly.  The peripherals see it registered
  // (dmem_*), i.e. in the data phase, so their reads (including reads with side
  // effects) answer combinationally in the cycle the core samples dmem_rdata.
  logic [31:0] ap_addr, ap_wdata;
  logic [3:0]  ap_be;
  logic        ap_we, ap_re;
  always_ff @(posedge clk) begin
    dmem_addr  <= ap_addr;
    dmem_wdata <= ap_wdata;
    dmem_be    <= ap_be;
    dmem_we    <= ap_we && !sys_rst;
    dmem_re    <= ap_re && !sys_rst;
  end

  logic        mtip, msip, meip, seip;

  // New-peripheral interrupt lines (declared early: referenced in the PLIC
  // source mux which precedes the peripheral instances).
  logic        pwm_irq, wdt_irq;

  // CLIC <-> core
  logic        clic_irq;
  logic [3:0]  clic_id;
  logic [7:0]  clic_level;
  logic [7:0]  clic_mil;
  logic [31:0] clic_mtvt;
  logic        clic_claim;
  logic [3:0]  clic_claim_id;

  five_sipp_es_core #(.RESET_ADDR(32'h0000_0000)) u_core (
    .clk(clk), .rst(sys_rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(ap_addr), .dmem_wdata(ap_wdata),
    .dmem_be(ap_be),     .dmem_we(ap_we),     .dmem_re(ap_re),
    .dmem_rdata(dmem_rdata), .dmem_valid(1'b1),
    .mtip(mtip), .msip(msip), .meip(meip), .seip(seip),
    .clic_irq(clic_irq), .clic_id(clic_id), .clic_level(clic_level),
    .clic_mil(clic_mil), .clic_mtvt(clic_mtvt),
    .clic_claim(clic_claim), .clic_claim_id(clic_claim_id),
    .retire_valid(), .retire_pc(), .retire_instr(),
    .retire_rd_we(), .retire_rd(), .retire_rd_val(),
    .halted(halted_o)
  );

  // -------------------------------------------------------------------------
  // Decoder
  // -------------------------------------------------------------------------
  logic iram_sel, dram_sel, uart_sel, clint_sel, plic_sel, tohost_sel;
  logic keccak_sel, prng_sel, clic_sel;
  logic gpio_sel, pwm_sel, wdt_sel, spi_sel;
  always_comb begin
    iram_sel = 1'b0; dram_sel = 1'b0; uart_sel = 1'b0;
    clint_sel = 1'b0; plic_sel = 1'b0; tohost_sel = 1'b0;
    keccak_sel = 1'b0; prng_sel = 1'b0; clic_sel = 1'b0;
    gpio_sel = 1'b0; pwm_sel = 1'b0; wdt_sel = 1'b0; spi_sel = 1'b0;
    casez (dmem_addr[31:24])
      8'h00:   iram_sel  = (dmem_addr[23:16] == 8'h00);
      8'h02:   clint_sel = (dmem_addr[23:16] == 8'h00);
      8'h03:   clic_sel  = 1'b1;                 // 0x0300_0000 CLIC
      8'h0C:   plic_sel  = 1'b1;
      8'h10:   uart_sel  = 1'b1;
      8'h11:   gpio_sel  = 1'b1;                 // 0x1100_0000 GPIO
      8'h12:   pwm_sel   = 1'b1;                 // 0x1200_0000 PWM/timer
      8'h13:   wdt_sel   = 1'b1;                 // 0x1300_0000 WDT
      8'h14:   spi_sel   = 1'b1;                 // 0x1400_0000 SPI
      8'h20:   tohost_sel = (dmem_addr[23:0] == 24'h0);
      8'h30: begin
        // 0x3000_0xxx → Keccak ; 0x3000_1xxx → PRNG
        if (dmem_addr[23:12] == 12'h000) keccak_sel = 1'b1;
        if (dmem_addr[23:12] == 12'h001) prng_sel   = 1'b1;
      end
      8'h80:   dram_sel  = (dmem_addr[23:16] == 8'h00);
      default: ;
    endcase
  end

  // -------------------------------------------------------------------------
  // IRAM
  // -------------------------------------------------------------------------
  logic [31:0] iram_b_rdata;
  five_sipp_es_bram #(.DEPTH(IRAM_WORDS), .MEMFILE(MEMFILE)) u_iram (
    .clk(clk),
    .a_addr(imem_addr),    .a_rdata(imem_rdata),
    .b_addr(ap_addr),      .b_wdata(ap_wdata),  .b_be(ap_be),
    .b_we(ap_we && !sys_rst && (ap_addr[31:16] == 16'h0000)),
    .b_rdata(iram_b_rdata)
  );

  // -------------------------------------------------------------------------
  // DRAM
  // -------------------------------------------------------------------------
  logic [31:0] dram_b_rdata;
  five_sipp_es_bram #(.DEPTH(DRAM_WORDS)) u_dram (
    .clk(clk),
    .a_addr(32'h0), .a_rdata(/*unused*/),
    .b_addr(ap_addr),      .b_wdata(ap_wdata),  .b_be(ap_be),
    .b_we(ap_we && !sys_rst && (ap_addr[31:16] == 16'h8000)),
    .b_rdata(dram_b_rdata)
  );

  // -------------------------------------------------------------------------
  // UART
  // -------------------------------------------------------------------------
  logic [15:0] uart_rdata;
  logic       uart_tx_irq, uart_rx_irq;
  five_sipp_es_uart #(.CLK_HZ(CLK_HZ), .BAUD(UART_BAUD)) u_uart (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[3:0]),
    .wdata(dmem_wdata[15:0]),
    .we(dmem_we && uart_sel),
    .re(dmem_re && uart_sel),
    .rdata(uart_rdata),
    .serial_tx(serial_tx),
    .serial_rx(serial_rx),
    .tx_irq(uart_tx_irq),
    .rx_irq(uart_rx_irq)
  );

  // -------------------------------------------------------------------------
  // CLINT
  // -------------------------------------------------------------------------
  logic [31:0] clint_rdata;
  five_sipp_es_clint u_clint (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[15:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && clint_sel),
    .rdata(clint_rdata),
    .mtip(mtip), .msip(msip)
  );

  // -------------------------------------------------------------------------
  // Software IRQ-inject register (0x2000_2000): lets firmware raise PLIC
  // sources under program control (for self-contained external-interrupt
  // tests, and for general SW-triggered device modelling).  Bit k, when set,
  // asserts PLIC source id (k+3) for one cycle — enough for the PLIC's sticky
  // pending latch to capture it.  The PLIC clears pending on claim, so a
  // single write raises one external interrupt.
  // -------------------------------------------------------------------------
  logic [7:0] swirq_pulse;
  always_ff @(posedge clk) begin
    if (sys_rst) swirq_pulse <= 8'h0;
    else if (dmem_we && (dmem_addr == 32'h2000_2000)) swirq_pulse <= dmem_wdata[7:0];
    else swirq_pulse <= 8'h0;   // one-cycle pulse
  end

  // -------------------------------------------------------------------------
  // PLIC — sources: id1=UART TX, id2=UART RX, id3..id5 = SW-inject bits 0..2,
  //                 id6 = PWM/timer periodic, id7 = WDT timeout.
  // (pwm_irq / wdt_irq are declared with their instances further below; SV
  //  allows the reference here since all are module-scope nets.)
  // -------------------------------------------------------------------------
  logic [31:0] plic_rdata;
  logic [7:0]  plic_src;
  always_comb begin
    plic_src    = 8'h0;
    plic_src[0] = uart_tx_irq;    // source id 1: UART TX done
    plic_src[1] = uart_rx_irq;    // source id 2: UART RX byte ready
    plic_src[2] = swirq_pulse[0]; // source id 3: SW-inject bit 0
    plic_src[3] = swirq_pulse[1]; // source id 4: SW-inject bit 1
    plic_src[4] = swirq_pulse[2]; // source id 5: SW-inject bit 2
    plic_src[5] = pwm_irq;        // source id 6: PWM/timer periodic
    plic_src[6] = wdt_irq;        // source id 7: WDT timeout
  end

  five_sipp_es_plic #(.N_SOURCES(8)) u_plic (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[23:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && plic_sel),
    .re(dmem_re && plic_sel),
    .rdata(plic_rdata),
    .src(plic_src),
    .meip(meip), .seip(seip)
  );

  // -------------------------------------------------------------------------
  // CLIC — Core-Local Interrupt Controller (hardware-vectored, preemptive).
  //   Register interface at 0x0300_0000; interrupt offer wired to the core.
  //   Software raises a CLIC interrupt by writing its clicintip bit.
  // -------------------------------------------------------------------------
  logic [31:0] clic_rdata;
  five_sipp_es_clic #(.N_IRQ(8)) u_clic (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[15:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && clic_sel),
    .rdata(clic_rdata),
    .mil_in(clic_mil),
    .irq(clic_irq), .irq_id(clic_id), .irq_level(clic_level),
    .claim(clic_claim), .claim_id(clic_claim_id)
  );

  // -------------------------------------------------------------------------
  // Keccak-f[1600] accelerator
  // -------------------------------------------------------------------------
  logic [31:0] keccak_rdata;
  logic        keccak_busy;
  five_sipp_es_keccak u_keccak (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[11:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && keccak_sel),
    .rdata(keccak_rdata),
    .busy(keccak_busy)
  );

  // -------------------------------------------------------------------------
  // Pseudo-random number source: a deterministic LFSR for simulation.
  // -------------------------------------------------------------------------
  logic [31:0] prng_rdata;
  five_sipp_es_prng u_prng (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[3:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && prng_sel),
    .re(dmem_re && prng_sel),
    .rdata(prng_rdata)
  );

  // -------------------------------------------------------------------------
  // GPIO: out / in / direction with atomic set-clear-toggle
  // -------------------------------------------------------------------------
  localparam int GPIO_W = 8;
  logic [31:0]        gpio_rdata;
  five_sipp_es_gpio #(.WIDTH(GPIO_W)) u_gpio (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[4:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && gpio_sel),
    .rdata(gpio_rdata),
    .gpio_out(gpio_out), .gpio_dir(gpio_dir), .gpio_in(gpio_in)
  );

  // -------------------------------------------------------------------------
  // PWM / general timer — periodic interrupt distinct from CLINT mtimer.
  // -------------------------------------------------------------------------
  logic [31:0] pwm_rdata;
  five_sipp_es_pwm u_pwm (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[4:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && pwm_sel),
    .rdata(pwm_rdata),
    .pwm_out(pwm_out), .irq(pwm_irq)
  );

  // -------------------------------------------------------------------------
  // Watchdog — kick or it fires (interrupt + reset request).
  // -------------------------------------------------------------------------
  logic [31:0] wdt_rdata;
  five_sipp_es_wdt u_wdt (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[4:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && wdt_sel),
    .rdata(wdt_rdata),
    .irq(wdt_irq), .rst_req(wdt_rst_req)
  );

  // -------------------------------------------------------------------------
  // SPI master (mode 0)
  // -------------------------------------------------------------------------
  logic [31:0] spi_rdata;
  five_sipp_es_spi u_spi (
    .clk(clk), .rst(sys_rst),
    .addr(dmem_addr[3:0]),
    .wdata(dmem_wdata),
    .we(dmem_we && spi_sel),
    .re(dmem_re && spi_sel),
    .rdata(spi_rdata),
    .spi_sck(spi_sck), .spi_mosi(spi_mosi),
    .spi_miso(spi_miso), .spi_cs_n(spi_cs_n)
  );

  // -------------------------------------------------------------------------
  // Read mux
  // -------------------------------------------------------------------------
  always_comb begin
    dmem_rdata = 32'h0;
    if (iram_sel) begin
      dmem_rdata = iram_b_rdata;
    end else if (dram_sel) begin
      dmem_rdata = dram_b_rdata;
    end else if (uart_sel) begin
      dmem_rdata = {16'h0, uart_rdata};
    end else if (clint_sel) begin
      dmem_rdata = clint_rdata;
    end else if (plic_sel) begin
      dmem_rdata = plic_rdata;
    end else if (clic_sel) begin
      dmem_rdata = clic_rdata;
    end else if (keccak_sel) begin
      dmem_rdata = keccak_rdata;
    end else if (prng_sel) begin
      dmem_rdata = prng_rdata;
    end else if (gpio_sel) begin
      dmem_rdata = gpio_rdata;
    end else if (pwm_sel) begin
      dmem_rdata = pwm_rdata;
    end else if (wdt_sel) begin
      dmem_rdata = wdt_rdata;
    end else if (spi_sel) begin
      dmem_rdata = spi_rdata;
    end else if (tohost_sel) begin
      dmem_rdata = 32'h0;
    end
  end

  // -------------------------------------------------------------------------
  // tohost — testbench handshake
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (sys_rst) begin
      tohost    <= 32'h0;
      tohost_we <= 1'b0;
    end else begin
      tohost_we <= 1'b0;
      if (dmem_we && tohost_sel) begin
        tohost    <= dmem_wdata;
        tohost_we <= 1'b1;
      end
    end
  end

  // -------------------------------------------------------------------------
  // LEDs
  // -------------------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (sys_rst) leds <= 8'h0;
    else if (dmem_we && (dmem_addr == 32'h2000_1000)) leds <= dmem_wdata[7:0];
  end

endmodule

`default_nettype wire
