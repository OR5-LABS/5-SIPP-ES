// ============================================================================
// five_sipp_es_clint.sv — Core-Local Interruptor: MTIME, MTIMECMP, MSIP
// Register map (offsets within CLINT base):
//   0x0000 MSIP        (bit 0 = msip)
//   0x4000 MTIMECMP_LO
//   0x4004 MTIMECMP_HI
//   0xBFF8 MTIME_LO
//   0xBFFC MTIME_HI
// MTIME increments every clock; MTIP asserted when mtime >= mtimecmp.
// ============================================================================

`default_nettype none

module five_sipp_es_clint (
  input  wire logic        clk, rst,
  input  wire logic [15:0] addr,
  input  wire logic [31:0] wdata,
  input  wire logic        we,
  output logic [31:0] rdata,
  output logic        mtip, msip
);

  logic [63:0] mtime;
  logic [63:0] mtimecmp;
  logic [3:0]  msip_reg;

  always_ff @(posedge clk) begin
    if (rst) mtime <= 64'h0;
    else     mtime <= mtime + 64'd1;
  end

  always_ff @(posedge clk) begin
    if (rst) begin
      mtimecmp <= 64'hFFFF_FFFF_FFFF_FFFF;
      msip_reg <= 4'h0;
    end else if (we) begin
      case (addr)
        16'h0000: msip_reg        <= wdata[3:0];
        16'h4000: mtimecmp[31: 0] <= wdata;
        16'h4004: mtimecmp[63:32] <= wdata;
        16'hBFF8: mtime[31: 0]    <= wdata;
        16'hBFFC: mtime[63:32]    <= wdata;
        default: ;
      endcase
    end
  end

  always_comb begin
    case (addr)
      16'h0000: rdata = {28'h0, msip_reg};
      16'h4000: rdata = mtimecmp[31: 0];
      16'h4004: rdata = mtimecmp[63:32];
      16'hBFF8: rdata = mtime[31: 0];
      16'hBFFC: rdata = mtime[63:32];
      default:  rdata = 32'h0;
    endcase
  end

  assign mtip = (mtime >= mtimecmp);
  assign msip = msip_reg[0];

endmodule

`default_nettype wire
