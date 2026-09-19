#!/usr/bin/env bash
# ============================================================================
# run_isa_rvc.sh -- RV32C stress run of the official riscv-tests.
#
# Builds ALL the suites run by run_isa.sh (rv32ui rv32um rv32ua rv32uc rv32mi
# rv32si) with -march=rv32imac, so the assembler emits 16-bit instructions
# wherever it can.  Every test then runs with 2-byte PCs, 32-bit instructions
# that straddle word boundaries, compressed branches/jumps and traps taken on
# compressed instructions, all through the same test bodies and pass criteria
# as the standard run.  Skips are identical to run_isa.sh (same SKIP list).
#
#   ./run_isa_rvc.sh                  all suites
#   ./run_isa_rvc.sh rv32ui           selected suites only
# ============================================================================
cd "$(dirname "$0")"
ISA_MARCH=rv32imac exec bash ./run_isa.sh "$@"
