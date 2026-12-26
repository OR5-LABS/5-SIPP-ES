// ============================================================================
// five_sipp_es_gpio.sv — N-bit General-Purpose I/O
//
// Register map (word offsets within GPIO base, byte addr):
//   0x00 RW : OUT   — output data register (drives pin when dir bit = 1)
//   0x04 R  : IN    — synchronized value sampled on the input pins
//   0x08 RW : DIR   — direction: bit=1 => output (drive), bit=0 => input
//   0x0C W1S: SET   — write-1-to-set:   OUT |=  wdata
//   0x10 W1C: CLR   — write-1-to-clear: OUT &= ~wdata
//   0x14 W1T: TGL   — write-1-to-toggle:OUT ^=  wdata
//
// The external pin bus `gpio_pins_o` presents OUT masked by DIR (output bits),
// and `gpio_pins_i` is sampled (double-flopped) into the IN register.  A
// testbench can loop gpio_pins_o back to gpio_pins_i, or read the driven value
// directly, to check behaviour.
// ============================================================================

`default_nettype none

module five_sipp_es_gpio #(
  parameter int WIDTH = 8
)(
  input  wire logic              clk, rst,
  input  wire logic [4:0]        addr,          // byte offset within GPIO
  input  wire logic [31:0]       wdata,
  input  wire logic              we,
  output logic [31:0]       rdata,
  // External pins
  output logic [WIDTH-1:0]  gpio_out,      // driven outputs (OUT & DIR)
  output logic [WIDTH-1:0]  gpio_dir,      // direction (1 = output)
  input  wire logic [WIDTH-1:0]  gpio_in        // raw input pins
);

  logic [WIDTH-1:0] out_r, dir_r;
  logic [WIDTH-1:0] in_sync0, in_sync1;

  // Double-flop input synchronizer
  always_ff @(posedge clk) begin
    if (rst) begin
      in_sync0 <= '0;
      in_sync1 <= '0;
    end else begin
      in_sync0 <= gpio_in;
      in_sync1 <= in_sync0;
    end
  end

  // Register writes (OUT / DIR / atomic set-clear-toggle)
  always_ff @(posedge clk) begin
    if (rst) begin
      out_r <= '0;
      dir_r <= '0;
    end else if (we) begin
      case (addr)
        5'h00:   out_r <= wdata[WIDTH-1:0];              // OUT
        5'h08:   dir_r <= wdata[WIDTH-1:0];              // DIR
        5'h0C:   out_r <= out_r |  wdata[WIDTH-1:0];     // SET (W1S)
        5'h10:   out_r <= out_r & ~wdata[WIDTH-1:0];     // CLR (W1C)
        5'h14:   out_r <= out_r ^  wdata[WIDTH-1:0];     // TGL (W1T)
        default: ;
      endcase
    end
  end

  assign gpio_dir = dir_r;
  assign gpio_out = out_r & dir_r;                    // only output bits drive

  // Read mux
  always_comb begin
    case (addr)
      5'h00:   rdata = {{(32-WIDTH){1'b0}}, out_r};
      5'h04:   rdata = {{(32-WIDTH){1'b0}}, in_sync1};
      5'h08:   rdata = {{(32-WIDTH){1'b0}}, dir_r};
      default: rdata = 32'h0;
    endcase
  end

endmodule

`default_nettype wire
