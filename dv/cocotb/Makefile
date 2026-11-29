# dv/cocotb/Makefile — cocotb + Verilator verification for 5-SIPP-ES
TOPLEVEL_LANG = verilog
SIM ?= verilator
TOPLEVEL = five_sipp_es_core
MODULE = test_5_sipp_es_cocotb
override VLT_VERSION := 5.049

ROOT := $(abspath ../..)
C := $(ROOT)/rtl/core

VERILOG_SOURCES = \
	$(C)/five_sipp_es_pkg.sv \
	$(C)/five_sipp_es_alu.sv \
	$(C)/five_sipp_es_regfile.sv \
	$(C)/five_sipp_es_decode.sv \
	$(C)/five_sipp_es_compress.sv \
	$(C)/five_sipp_es_hazard.sv \
	$(C)/five_sipp_es_pmp.sv \
	$(C)/five_sipp_es_csr.sv \
	$(C)/five_sipp_es_core.sv

EXTRA_ARGS += -I$(C) \
	--timing --coverage-line \
	-Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-PINMISSING -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD

PLUSARGS += +verilator+coverage+file+$(ROOT)/sim/cov_cocotb.dat

include $(shell cocotb-config --makefiles)/Makefile.sim
