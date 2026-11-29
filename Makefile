# ============================================================================
# 5-SIPP-ES Top-Level Makefile (formerly 5-SIPP-ES, RV32IMAC Microcontroller SoC)
# ============================================================================

SHELL := /usr/bin/env bash
PYTHON ?= python3

.PHONY: all sim bench coremark dhrystone test isa rvc arch arch-zcb clean distclean help formal cocotb rand-cosim coverage

all: sim

sim:
	./build.sh sim

bench: coremark dhrystone

coremark:
	cd coremark && ./run_coremark.sh

dhrystone:
	cd dhrystone && ./run_dhrystone.sh

isa:
	./run_isa.sh

rvc:
	./run_isa_rvc.sh
	./run_rvc_directed.sh

arch:
	./build.sh arch

arch-zcb:
	./run_arch_test.sh

test: sim bench isa rvc arch arch-zcb
	./run_tests.sh

clean:
	./build.sh clean
	rm -rf arch-test/build sim build/make-sim *.vcd coremark/src/coremark_sim.log dhrystone/src/dhrystone_sim.log

distclean: clean
	rm -rf build/

help:
	@echo "5-SIPP-ES SoC Build System (Verilator 5.0+)"
	@echo "Targets:"
	@echo "  make sim        - Build Verilator simulator and run 16-test SoC gate"
	@echo "  make bench      - Run CoreMark and Dhrystone 2.1 benchmarks"
	@echo "  make coremark   - Run CoreMark benchmark"
	@echo "  make dhrystone  - Run Dhrystone 2.1 benchmark"
	@echo "  make isa        - Run official riscv-tests ISA suite (RV32IMAC_Zicsr_Zbb)"
	@echo "  make rvc        - Run RVC stress suite and directed tests"
	@echo "  make arch       - Run official riscv-arch-test I/M/C/privilege/Zifencei suites (upstream reference signatures)"
	@echo "  make arch-zcb   - Run the Zcb compliance flow (self-derived reference signatures)"
	@echo "  make test       - Run all test suites and regressions via run_tests.sh"
	@echo "  make clean      - Remove build and simulation artifacts"

formal:
	chmod +x formal/run_formal.sh && ./formal/run_formal.sh

cocotb:
	mkdir -p sim
	$(MAKE) -C dv/cocotb VLT_VERSION=5.049

rand-cosim:
	python3 dv/riscv_dv/gen_and_cosim.py --seeds 5

coverage:
	./tests/run_coverage.sh

