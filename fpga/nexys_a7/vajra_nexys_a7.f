# Vajra-on-Nexys-A7 RTL file list (consumed by Vivado read_verilog,
# yosys read_verilog, and iverilog -f).
#
# Order matters: vajra_pkg first, then leaf modules, then the SoC, then the
# board top wrapper. Common files (pll stub + reset sync) are pulled from
# D:\shakti\common\rtl.
../../rtl/core/vajra_pkg.sv
../../rtl/core/vajra_alu.sv
../../rtl/core/vajra_compress.sv
../../rtl/core/vajra_csr.sv
../../rtl/core/vajra_decode.sv
../../rtl/core/vajra_hazard.sv
../../rtl/core/vajra_pmp.sv
../../rtl/core/vajra_regfile.sv
../../rtl/core/vajra_core.sv
../../rtl/soc/vajra_bram.sv
../../rtl/soc/vajra_clint.sv
../../rtl/soc/vajra_keccak.sv
../../rtl/soc/vajra_plic.sv
../../rtl/soc/vajra_trng.sv
../../rtl/soc/vajra_uart.sv
../../rtl/soc/vajra_soc.sv
../../../../common/rtl/common_reset_sync.sv
../../../../common/rtl/common_pll_stub.sv
vajra_nexys_a7.sv
