# ============================================================================
# vajra/Makefile — build & run the vajra SoC under Icarus Verilog
# ============================================================================

# Allow Icarus paths under Windows that are typically not on $PATH for Make
IVERILOG ?= iverilog
VVP      ?= vvp

RTL_CORE := rtl/core
RTL_SOC  := rtl/soc
TB_DIR   := tb
SIM_DIR  := sim
PROGS    := programs

PKG       := $(RTL_CORE)/vajra_pkg.sv

CORE_SRCS := $(PKG) \
             $(RTL_CORE)/vajra_alu.sv \
             $(RTL_CORE)/vajra_regfile.sv \
             $(RTL_CORE)/vajra_decode.sv \
             $(RTL_CORE)/vajra_compress.sv \
             $(RTL_CORE)/vajra_hazard.sv \
             $(RTL_CORE)/vajra_pmp.sv \
             $(RTL_CORE)/vajra_csr.sv \
             $(RTL_CORE)/vajra_core.sv

SOC_SRCS  := $(RTL_SOC)/vajra_bram.sv \
             $(RTL_SOC)/vajra_uart.sv \
             $(RTL_SOC)/vajra_clint.sv \
             $(RTL_SOC)/vajra_plic.sv \
             $(RTL_SOC)/vajra_keccak.sv \
             $(RTL_SOC)/vajra_trng.sv \
             $(RTL_SOC)/vajra_soc.sv

TB_SRCS   := $(TB_DIR)/tb_vajra.sv

ALL_SRCS  := $(CORE_SRCS) $(SOC_SRCS) $(TB_SRCS)

SIM_OUT   := $(SIM_DIR)/tb_vajra
IMEM      ?= $(PROGS)/build/smoke.hex

.PHONY: all sim build clean

all: sim

$(PROGS)/build/smoke.hex: $(PROGS)/build_smoke.py | $(PROGS)/build
	python $<

$(PROGS)/build:
	mkdir -p $@

$(SIM_DIR):
	mkdir -p $@

$(SIM_OUT): $(ALL_SRCS) | $(SIM_DIR)
	$(IVERILOG) -g2012 \
	            -I $(RTL_CORE) -I $(RTL_SOC) \
	            -o $@ $(ALL_SRCS)

build: $(SIM_OUT) $(PROGS)/build/smoke.hex

sim: build
	$(VVP) $(SIM_OUT) +IMEM=$(IMEM)

clean:
	rm -rf $(SIM_DIR) $(PROGS)/build *.vcd
