# ============================================================================
# 5-SIPP-ES Top-Level Makefile (formerly 5-SIPP-ES, RV32IMAC Microcontroller SoC)
# ============================================================================

SHELL := /usr/bin/env bash
PYTHON ?= python3

.PHONY: all sim test clean distclean help

all: sim

sim:
	./build.sh sim

test: sim
	./run_tests.sh

clean:
	./build.sh clean
	rm -rf sim build/make-sim *.vcd

distclean: clean
	rm -rf build/

help:
	@echo "5-SIPP-ES SoC Build System (Verilator 5.0+)"
	@echo "Targets:"
	@echo "  make sim        - Build Verilator simulator and run 16-test SoC gate"
	@echo "  make test       - Run all test suites and regressions via run_tests.sh"
	@echo "  make clean      - Remove build and simulation artifacts"
