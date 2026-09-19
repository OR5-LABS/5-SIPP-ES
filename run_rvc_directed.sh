#!/usr/bin/env bash
# ============================================================================
# run_rvc_directed.sh -- directed RV32C tests (tests/isa/rvc_directed).
#
#   straddle  32-bit instructions that straddle a word boundary: straight-line
#             runs, jump/branch/JALR targets, load-use stall, 16/32 mixing
#   cjump     C.BEQZ/C.BNEZ/C.J forward and backward, C.JAL/C.JALR/JAL link
#             values (pc + length) from both halves of a word, C.JR
#   ctrap     traps on 16-bit and straddling instructions: mcause, mepc and
#             mtval (C.EBREAK, reserved/all-zero/C.FLW encodings, misaligned
#             C.LW/C.SW, illegal straddling instruction), MRET to both halves
#
# The tests use the riscv-tests "p" environment and macros and run through
# run_isa.sh (same testbench and pass criterion: first tohost write == 1).
# Their bodies place every instruction explicitly (.option norvc plus
# explicit c.* mnemonics), so the result does not depend on -march.
# ============================================================================
cd "$(dirname "$0")"
exec bash ./run_isa.sh rvc_directed
