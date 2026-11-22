// ============================================================================
// five_sipp_es_bram.sv — Dual-port synchronous BRAM, 32-bit word addressing.
// Port A: instruction fetch read-only.  Port B: data RW with byte enables.
// ============================================================================

`default_nettype none

module five_sipp_es_bram #(
  parameter int DEPTH = 16384,           // 64 KB
  parameter     MEMFILE = ""             // optional $readmemh init image (FPGA)
)(
  input  logic        clk,
  input  logic        rst,
  input  logic [31:0] a_addr,
  output logic [31:0] a_rdata,
  input  logic [31:0] b_addr,
  input  logic [31:0] b_wdata,
  input  logic [3:0]  b_be,
  input  logic        b_we,
  input  logic        b_re,
  output logic [31:0] b_rdata,
  output logic        b_valid
);

  (* ram_style = "block" *)
  logic [31:0] mem [0:DEPTH-1];

  // FPGA: bake firmware into the BRAM at synthesis (Vivado/Libero emit BRAM
  // INIT strings). Empty default => no-op, so simulation is unchanged.
  initial if (MEMFILE != "") $readmemh(MEMFILE, mem);

  // Port A: asynchronous (combinational) read — pipeline expects 0-cycle imem
  logic [13:0] a_word_addr;
  assign a_word_addr = a_addr[15:2];
  assign a_rdata = mem[a_word_addr];

  logic [13:0] b_word_addr;
  assign b_word_addr = b_addr[15:2];

  always_ff @(posedge clk) begin
    if (b_we) begin
      if (b_be[0]) mem[b_word_addr][ 7: 0] <= b_wdata[ 7: 0];
      if (b_be[1]) mem[b_word_addr][15: 8] <= b_wdata[15: 8];
      if (b_be[2]) mem[b_word_addr][23:16] <= b_wdata[23:16];
      if (b_be[3]) mem[b_word_addr][31:24] <= b_wdata[31:24];
    end
    if (b_re) b_rdata <= mem[b_word_addr];
  end

  // One-cycle access latency: a request is acknowledged in the cycle after
  // it is first presented.  The "& ~b_valid" makes each acknowledge belong to
  // exactly one request; without it, a request that directly followed another
  // (store then load in back-to-back MEM cycles) saw the previous access's
  // valid and completed immediately with stale b_rdata.
  always_ff @(posedge clk) begin
    if (rst) b_valid <= 1'b0;
    else     b_valid <= (b_re | b_we) & ~b_valid;
  end

endmodule

`default_nettype wire
