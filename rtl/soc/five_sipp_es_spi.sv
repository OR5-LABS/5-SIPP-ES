// ============================================================================
// five_sipp_es_spi.sv — Simple SPI master (Mode 0: CPOL=0, CPHA=0)
//
// Writing a byte to TXDATA starts an 8-bit, MSB-first transfer.  MOSI presents
// the current MSB while SCK is low; the slave's MISO is sampled on the rising
// edge of SCK and shifted in.  When 8 bits have moved the shift register holds
// the received byte and BUSY drops.  SCK rate is set by a clock divider.
//
// Register map (byte offset within SPI base):
//   0x00 RW : CTRL     bit0 = enable, bit[15:8] = clock divider (SCK half-period
//                      in system clocks; default 1 => SCK toggles every 2 clk)
//   0x04 W  : TXDATA   write low byte to start a transfer
//        R  : RXDATA   last received byte
//   0x08 R  : STATUS   bit0 = busy, bit1 = done (sticky, cleared on RXDATA read)
//   0x0C RW : CS       bit0 = chip-select (active-low driven onto spi_cs_n)
//
// Pins: spi_sck, spi_mosi (out), spi_miso (in), spi_cs_n (out, active low).
// A loopback test ties spi_miso = spi_mosi and checks RXDATA == TXDATA.
// ============================================================================

`default_nettype none

module five_sipp_es_spi (
  input  wire logic        clk, rst,
  input  wire logic [3:0]  addr,
  input  wire logic [31:0] wdata,
  input  wire logic        we,
  input  wire logic        re,
  output logic [31:0] rdata,
  // SPI pins
  output logic        spi_sck,
  output logic        spi_mosi,
  input  wire logic        spi_miso,
  output logic        spi_cs_n
);

  logic        en_r;
  logic [7:0]  div_r;
  logic        cs_r;

  logic [7:0]  shift_r;      // shift register (TX out MSB, RX in LSB)
  logic [3:0]  bit_cnt;      // bits remaining
  logic        busy_r, done_r;
  logic        sck_r;
  logic [7:0]  div_cnt;      // half-period timer
  logic [7:0]  rx_r;         // captured received byte

  // Effective divider: at least 1 (SCK half-period = div clocks)
  logic [7:0] div_eff;
  assign div_eff = (div_r == 8'h0) ? 8'h1 : div_r;

  always_ff @(posedge clk) begin
    if (rst) begin
      en_r    <= 1'b0;
      div_r   <= 8'h1;
      cs_r    <= 1'b1;         // idle: CS de-asserted (high)
      shift_r <= 8'h0;
      bit_cnt <= 4'h0;
      busy_r  <= 1'b0;
      done_r  <= 1'b0;
      sck_r   <= 1'b0;         // CPOL=0 idle low
      div_cnt <= 8'h0;
      rx_r    <= 8'h0;
    end else begin
      // ---- register writes ----
      if (we) begin
        case (addr)
          4'h0: begin en_r <= wdata[0]; div_r <= wdata[15:8]; end
          4'h4: if (en_r && !busy_r) begin
                  // start a transfer
                  shift_r <= wdata[7:0];
                  bit_cnt <= 4'd8;
                  busy_r  <= 1'b1;
                  done_r  <= 1'b0;
                  sck_r   <= 1'b0;
                  div_cnt <= div_eff - 8'h1;
                end
          4'hC: cs_r <= wdata[0];
          default: ;
        endcase
      end

      // clear sticky done on RXDATA read
      if (re && addr == 4'h4) done_r <= 1'b0;

      // ---- SPI bit engine (Mode 0) ----
      if (busy_r) begin
        if (div_cnt == 8'h0) begin
          div_cnt <= div_eff - 8'h1;
          if (!sck_r) begin
            // rising edge: sample MISO into LSB
            sck_r   <= 1'b1;
            shift_r <= {shift_r[6:0], spi_miso};
          end else begin
            // falling edge: advance bit / finish
            sck_r <= 1'b0;
            if (bit_cnt == 4'd1) begin
              busy_r <= 1'b0;
              done_r <= 1'b1;
              rx_r   <= shift_r;         // full received byte
            end
            bit_cnt <= bit_cnt - 4'd1;
          end
        end else begin
          div_cnt <= div_cnt - 8'h1;
        end
      end
    end
  end

  assign spi_sck  = sck_r;
  assign spi_mosi = shift_r[7];          // MSB-first
  assign spi_cs_n = cs_r;

  always_comb begin
    case (addr)
      4'h0:    rdata = {16'h0, div_r, 7'h0, en_r};
      4'h4:    rdata = {24'h0, rx_r};
      4'h8:    rdata = {30'h0, done_r, busy_r};
      4'hC:    rdata = {31'h0, cs_r};
      default: rdata = 32'h0;
    endcase
  end

endmodule

`default_nettype wire
