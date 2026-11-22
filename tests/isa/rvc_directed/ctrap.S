# See LICENSE for license details.
#*****************************************************************************
# ctrap.S
#-----------------------------------------------------------------------------
# Traps taken on 16-bit instructions and on straddling 32-bit ones:
# mcause, mepc (address of the trapping instruction) and mtval.  The handler
# resumes after the trapping instruction using its length (2 or 4, from the
# low bits of its first halfword), so MRET also lands on both halves of a
# word.  mtval for an illegal instruction holds the instruction bits (a
# 16-bit instruction zero-extended); for a breakpoint it holds the pc.

#include "riscv_test.h"
#include "test_macros.h"
#include "rvc_macros.h"

#define CHECK_TRAP(cause, epc_label, tval) \
  li t0, cause; bne s2, t0, fail; \
  la t0, epc_label; bne s3, t0, fail; \
  li t0, tval; bne s4, t0, fail

#define CHECK_TRAP_TVAL_LABEL(cause, epc_label, tval_label) \
  li t0, cause; bne s2, t0, fail; \
  la t0, epc_label; bne s3, t0, fail; \
  la t0, tval_label; bne s4, t0, fail

RVTEST_RV32M
RVTEST_CODE_BEGIN
  .option norvc
  .option norelax

  #-------------------------------------------------------------------------
  # Test 2: C.EBREAK in the lower half of a word
  #-------------------------------------------------------------------------
  li TESTNUM, 2
  li a0, 0
  li s2, 0
  EVEN_HALF
ct2_bp:
  RVC(c.ebreak)
  RVC(c.addi a0, 1)               # MRET target (mepc + 2)
  CHECK_TRAP_TVAL_LABEL(CAUSE_BREAKPOINT, ct2_bp, ct2_bp)
  li t0, 1
  bne a0, t0, fail
  CHECK_EVEN(ct2_bp)

  #-------------------------------------------------------------------------
  # Test 3: C.EBREAK in the upper half of a word
  #-------------------------------------------------------------------------
  li TESTNUM, 3
  li a0, 0
  li s2, 0
  ODD_HALF
ct3_bp:
  RVC(c.ebreak)
  addi a0, a0, 3                  # MRET target, word aligned
  CHECK_TRAP_TVAL_LABEL(CAUSE_BREAKPOINT, ct3_bp, ct3_bp)
  li t0, 3
  bne a0, t0, fail
  CHECK_ODD(ct3_bp)

  #-------------------------------------------------------------------------
  # Test 4: reserved 16-bit encoding (C.LWSP with rd = x0), upper half
  #-------------------------------------------------------------------------
  li TESTNUM, 4
  li a0, 0
  li s2, 0
  ODD_HALF
ct4_ill:
  .half 0x4002
  addi a0, a0, 4                  # MRET target, word aligned
  CHECK_TRAP(CAUSE_ILLEGAL_INSTRUCTION, ct4_ill, 0x4002)
  li t0, 4
  bne a0, t0, fail
  CHECK_ODD(ct4_ill)

  #-------------------------------------------------------------------------
  # Test 5: the all-zero instruction is illegal
  #-------------------------------------------------------------------------
  li TESTNUM, 5
  li a0, 0
  li s2, 0
  EVEN_HALF
ct5_ill:
  .half 0x0000
  addi a0, a0, 5                  # MRET target, straddles
  CHECK_TRAP(CAUSE_ILLEGAL_INSTRUCTION, ct5_ill, 0)
  li t0, 5
  bne a0, t0, fail
  CHECK_EVEN(ct5_ill)

  #-------------------------------------------------------------------------
  # Test 6: a C.FLW encoding is illegal (Five-SIPP-ES has no F extension)
  #-------------------------------------------------------------------------
  li TESTNUM, 6
  li s2, 0
  EVEN_HALF
ct6_ill:
  .half 0x6108                    # c.flw fa0, 0(a0)
  RVC(c.nop)
  CHECK_TRAP(CAUSE_ILLEGAL_INSTRUCTION, ct6_ill, 0x6108)
  CHECK_EVEN(ct6_ill)

  #-------------------------------------------------------------------------
  # Test 7: misaligned C.LW (upper half): mepc = the C.LW, mtval = address
  #-------------------------------------------------------------------------
  li TESTNUM, 7
  li s2, 0
  la a1, tdat + 2
  li a0, 0x77
  ODD_HALF
ct7_lw:
  RVC(c.lw a0, 0(a1))
  RVC(c.nop)
  CHECK_TRAP_TVAL_LABEL(CAUSE_MISALIGNED_LOAD, ct7_lw, tdat + 2)
  li t0, 0x77                     # destination not written
  bne a0, t0, fail
  CHECK_ODD(ct7_lw)

  #-------------------------------------------------------------------------
  # Test 8: misaligned C.SW (lower half)
  #-------------------------------------------------------------------------
  li TESTNUM, 8
  li s2, 0
  la a1, tdat + 1
  EVEN_HALF
ct8_sw:
  RVC(c.sw a0, 0(a1))
  RVC(c.nop)
  CHECK_TRAP_TVAL_LABEL(CAUSE_MISALIGNED_STORE, ct8_sw, tdat + 1)
  CHECK_EVEN(ct8_sw)

  #-------------------------------------------------------------------------
  # Test 9: illegal straddling 32-bit instruction; MRET onto a straddling one
  #-------------------------------------------------------------------------
  li TESTNUM, 9
  li a0, 0
  li s2, 0
  ODD_HALF
ct9_ill:
  .half 0x000b                    # custom-0 opcode: illegal on Five-SIPP-ES
  .half 0x1234
  addi a0, a0, 9                  # MRET target, straddles
  CHECK_TRAP(CAUSE_ILLEGAL_INSTRUCTION, ct9_ill, 0x1234000b)
  li t0, 9
  bne a0, t0, fail
  CHECK_ODD(ct9_ill)

  TEST_PASSFAIL

  # Record mcause/mepc/mtval in s2/s3/s4 and resume after the trapping
  # instruction.  Uses only t5/t6 (reserved for the trap path by the env).
  EVEN_HALF
  .global mtvec_handler
mtvec_handler:
  csrr s2, mcause
  csrr s3, mepc
  csrr s4, mtval
  lhu  t6, 0(s3)
  andi t6, t6, 3
  addi t5, s3, 2
  xori t6, t6, 3
  bnez t6, 1f                     # 16-bit: mepc + 2
  addi t5, t5, 2                  # 32-bit: mepc + 4
1:
  csrw mepc, t5
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA
  .align 2
tdat: .word 0x11223344, 0x55667788

RVTEST_DATA_END
