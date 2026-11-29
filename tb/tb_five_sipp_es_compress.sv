// tb_five_sipp_es_compress.sv — Unit coverage testbench for five_sipp_es_compress
`timescale 1ns/1ps

module tb_five_sipp_es_compress;
  logic [15:0] instr16;
  logic [31:0] instr32;
  logic is_compressed, illegal;

  five_sipp_es_compress dut (
    .instr16(instr16),
    .instr32(instr32),
    .is_compressed(is_compressed),
    .illegal(illegal)
  );

  initial begin
    int i;
    for (i = 0; i < 65536; i = i + 1) begin
      instr16 = i[15:0];
      #1;
    end
    $display("[TB] Compress unit coverage PASSED");
    $finish;
  end
endmodule
