# 5-SIPP-ES-on-Nexys-A7 RTL file list (consumed by Vivado read_verilog,
# yosys read_verilog, and iverilog -f).
#
# Order matters: five_sipp_es_pkg first, then leaf modules, then the SoC, then the
# board top wrapper. Common files (pll stub + reset sync) are pulled from
# D:\shakti\common\rtl.
../../rtl/core/five_sipp_es_pkg.sv
../../rtl/core/five_sipp_es_alu.sv
../../rtl/core/five_sipp_es_compress.sv
../../rtl/core/five_sipp_es_csr.sv
../../rtl/core/five_sipp_es_decode.sv
../../rtl/core/five_sipp_es_hazard.sv
../../rtl/core/five_sipp_es_pmp.sv
../../rtl/core/five_sipp_es_regfile.sv
../../rtl/core/five_sipp_es_core.sv
../../rtl/soc/five_sipp_es_bram.sv
../../rtl/soc/five_sipp_es_clint.sv
../../rtl/soc/five_sipp_es_keccak.sv
../../rtl/soc/five_sipp_es_plic.sv
../../rtl/soc/five_sipp_es_trng.sv
../../rtl/soc/five_sipp_es_uart.sv
../../rtl/soc/five_sipp_es_soc.sv
../../../../common/rtl/common_reset_sync.sv
../../../../common/rtl/common_pll_stub.sv
five_sipp_es_nexys_a7.sv
