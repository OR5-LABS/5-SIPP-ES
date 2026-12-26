// ============================================================================
// five_sipp_es_bram.sv — Dual-port synchronous BRAM, 32-bit word addressing.
// Port A: instruction fetch read-only.  Port B: data RW with byte enables.
// Both ports are clocked on the rising edge and have one clock of read latency.
// ============================================================================

`default_nettype none

module five_sipp_es_bram #(
  parameter int DEPTH = 16384,           // 64 KB
  parameter     MEMFILE = ""             // optional $readmemh init image (FPGA)
)(
  input  wire logic        clk,
  input  wire logic [31:0] a_addr,
  output logic [31:0] a_rdata,
  input  wire logic [31:0] b_addr,
  input  wire logic [31:0] b_wdata,
  input  wire logic [3:0]  b_be,
  input  wire logic        b_we,
  output logic [31:0] b_rdata
);
  localparam int AW = $clog2(DEPTH);

  (* ram_style = "block" *)
  logic [31:0] mem [0:DEPTH-1];

  // FPGA: bake firmware into the BRAM at synthesis (Vivado/Libero emit BRAM
  // INIT strings). Empty default => no-op, so simulation is unchanged.
  initial if (MEMFILE != "") $readmemh(MEMFILE, mem);

  wire [AW-1:0] a_word_addr = a_addr[AW+1:2];
  wire [AW-1:0] b_word_addr = b_addr[AW+1:2];

  // Port A: synchronous read (a_rdata belongs to the a_addr of the previous clock)
  always_ff @(posedge clk) a_rdata <= mem[a_word_addr];

  // Port B: synchronous read / byte write
  always_ff @(posedge clk) begin
    for (int i = 0; i < 4; i++)
      if (b_we && b_be[i]) mem[b_word_addr][8*i +: 8] <= b_wdata[8*i +: 8];
    b_rdata <= mem[b_word_addr];
  end

endmodule

`default_nettype wire
