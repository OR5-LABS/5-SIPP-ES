# See LICENSE for license details.
#*****************************************************************************
# zcb.S
#-----------------------------------------------------------------------------
# Directed tests for the Zcb 16-bit encodings that the official
# riscv-arch-test Zcb suite (run_arch_test.sh) does not reach:
#
#   - every Zcb instruction executed from the upper half of a word, so the
#     expansion is exercised on the halfword-granular fetch path
#   - the encodings the RV32 expander must reject: the reserved funct6 values
#     in quadrant 0, C.SH with bit 6 set, the RV64-only C.SUBW / C.ADDW /
#     C.ZEXT.W, and the two reserved unary selectors.  Each must raise an
#     illegal-instruction trap with mtval holding the 16 instruction bits.
#
# The bodies are assembled with .option norvc, so every plain mnemonic is a
# 32-bit instruction and the halfword an instruction starts on is exact; the
# Zcb instructions are emitted explicitly through ZCB().

#include "riscv_test.h"
#include "test_macros.h"
#include "rvc_macros.h"

#define CHECK_TRAP(cause, epc_label, tval) \
  li t0, cause; bne s2, t0, fail; \
  la t0, epc_label; bne s3, t0, fail; \
  li t0, tval; bne s4, t0, fail

# Check that the 16-bit encoding <enc>, placed in the upper half of a word,
# raises an illegal-instruction trap reporting itself in mtval.
#define RESERVED(num, enc)                                   \
  li TESTNUM, num;                                           \
  li a0, 0;                                                  \
  li s2, 0;                                                  \
  ODD_HALF;                                                  \
9:                                                           \
  .half enc;                                                 \
  addi a0, a0, num;               /* MRET target */          \
  CHECK_TRAP(CAUSE_ILLEGAL_INSTRUCTION, 9b, enc);            \
  li t0, num;                                                \
  bne a0, t0, fail;                                          \
  CHECK_ODD(9b)

RVTEST_RV32M
RVTEST_CODE_BEGIN
  .option norvc
  .option norelax

  #-------------------------------------------------------------------------
  # Test 2: the unary Zcb ops, each in the upper half of a word
  #-------------------------------------------------------------------------
  li TESTNUM, 2
  li s0, 0x89abcdef
  ODD_HALF
zb2:
  ZCB(c.zext.b s0)
  li t0, 0xef
  bne s0, t0, fail
  CHECK_ODD(zb2)

  li TESTNUM, 3
  li s0, 0x89abcdef
  ODD_HALF
zb3:
  ZCB(c.sext.b s0)
  li t0, 0xffffffef
  bne s0, t0, fail
  CHECK_ODD(zb3)

  li TESTNUM, 4
  li s0, 0x89abcdef
  ODD_HALF
zb4:
  ZCB(c.zext.h s0)
  li t0, 0x0000cdef
  bne s0, t0, fail
  CHECK_ODD(zb4)

  li TESTNUM, 5
  li s0, 0x89abcdef
  ODD_HALF
zb5:
  ZCB(c.sext.h s0)
  li t0, 0xffffcdef
  bne s0, t0, fail
  CHECK_ODD(zb5)

  li TESTNUM, 6
  li s0, 0x89abcdef
  ODD_HALF
zb6:
  ZCB(c.not s0)
  li t0, 0x76543210
  bne s0, t0, fail
  CHECK_ODD(zb6)

  #-------------------------------------------------------------------------
  # Test 7: C.MUL keeps the low 32 bits of the product
  #-------------------------------------------------------------------------
  li TESTNUM, 7
  li s0, 0x00010001
  li s1, 0x00010001
  ODD_HALF
zb7:
  ZCB(c.mul s0, s1)
  li t0, 0x00020001
  bne s0, t0, fail
  CHECK_ODD(zb7)

  #-------------------------------------------------------------------------
  # Test 8: the Zcb loads, each offset and each width
  #-------------------------------------------------------------------------
  li TESTNUM, 8
  la s1, tdat                     # 0x9988ff01, 0x77667fee
  ODD_HALF
zb8:
  ZCB(c.lbu s0, 3(s1))
  li t0, 0x99
  bne s0, t0, fail
  CHECK_ODD(zb8)

  li TESTNUM, 9
  la s1, tdat
  ODD_HALF
zb9:
  ZCB(c.lbu s0, 1(s1))
  li t0, 0xff
  bne s0, t0, fail
  CHECK_ODD(zb9)

  li TESTNUM, 10
  la s1, tdat
  ODD_HALF
zb10:
  ZCB(c.lhu s0, 2(s1))
  li t0, 0x00009988
  bne s0, t0, fail
  CHECK_ODD(zb10)

  li TESTNUM, 11
  la s1, tdat
  ODD_HALF
zb11:
  ZCB(c.lh s0, 2(s1))
  li t0, 0xffff9988
  bne s0, t0, fail
  CHECK_ODD(zb11)

  li TESTNUM, 12
  la s1, tdat + 4
  ODD_HALF
zb12:
  ZCB(c.lh s0, 0(s1))
  li t0, 0x00007fee
  bne s0, t0, fail
  CHECK_ODD(zb12)

  #-------------------------------------------------------------------------
  # Test 13: the Zcb stores write exactly one byte / one halfword
  #-------------------------------------------------------------------------
  li TESTNUM, 13
  la s1, tdat
  li s0, 0x5a
  ODD_HALF
zb13:
  ZCB(c.sb s0, 1(s1))
  lw t0, 0(s1)
  li t1, 0x99885a01
  bne t0, t1, fail
  CHECK_ODD(zb13)

  li TESTNUM, 14
  la s1, tdat
  li s0, 0x1234
  ODD_HALF
zb14:
  ZCB(c.sh s0, 2(s1))
  lw t0, 0(s1)
  li t1, 0x12345a01
  bne t0, t1, fail
  CHECK_ODD(zb14)

  #-------------------------------------------------------------------------
  # Tests 15..21: encodings the RV32 expander must reject
  #-------------------------------------------------------------------------
  RESERVED(15, 0x9000)            # quadrant 0, funct6 = 100100 (reserved)
  RESERVED(16, 0x8c40)            # C.SH with bit 6 set (reserved)
  RESERVED(17, 0x9c01)            # C.SUBW  (RV64 only)
  RESERVED(18, 0x9c21)            # C.ADDW  (RV64 only)
  RESERVED(19, 0x9c71)            # C.ZEXT.W (RV64 only)
  RESERVED(20, 0x9c79)            # unary selector 110 (reserved)
  RESERVED(21, 0x9c7d)            # unary selector 111 (reserved)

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
tdat: .word 0x9988ff01, 0x77667fee

RVTEST_DATA_END
