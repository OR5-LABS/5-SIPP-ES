# See LICENSE for license details.
#*****************************************************************************
# straddle.S
#-----------------------------------------------------------------------------
# 32-bit instructions that start on the upper half of a word (pc[1] = 1) and
# so straddle a word boundary: straight-line runs, jump/branch/JALR targets
# (fetch buffer empty after the redirect), a load-use stall on a straddling
# consumer, and mixed 16/32-bit sequences.

#include "riscv_test.h"
#include "test_macros.h"
#include "rvc_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN
  .option norvc
  .option norelax

  #-------------------------------------------------------------------------
  # Test 2: a straight-line run of straddling 32-bit instructions
  #-------------------------------------------------------------------------
  li TESTNUM, 2
  EVEN_HALF
  RVC(c.li a0, 0)
st2_lui:
  lui  a1, 0x12345                # straddles
  addi a1, a1, 0x678              # straddles
  xori a1, a1, 0x0ff              # straddles
  RVC(c.addi a0, 3)
  addi a0, a0, 0x10               # word aligned again
  li t0, 0x12345678 ^ 0xff
  bne a1, t0, fail
  li t0, 0x13
  bne a0, t0, fail
  CHECK_ODD(st2_lui)

  #-------------------------------------------------------------------------
  # Test 3: JAL onto a straddling instruction (fetch needs the next word)
  #-------------------------------------------------------------------------
  li TESTNUM, 3
  li a2, 0
  j st3_target
  ODD_HALF
st3_target:
  addi a2, a2, 0x11               # straddles, jump target
  addi a2, a2, 0x22               # straddles
  li t0, 0x33
  bne a2, t0, fail
  CHECK_ODD(st3_target)

  #-------------------------------------------------------------------------
  # Test 4: backward taken branch (itself straddling) onto a straddling target
  #-------------------------------------------------------------------------
  li TESTNUM, 4
  li a3, 0
  li a4, 4
  ODD_HALF
st4_loop:
  addi a3, a3, 5                  # straddles, branch target
  addi a4, a4, -1                 # straddles
  bnez a4, st4_loop               # straddles
  li t0, 20
  bne a3, t0, fail
  CHECK_ODD(st4_loop)

  #-------------------------------------------------------------------------
  # Test 5: JALR from and to straddling instructions; link = pc + 4
  #-------------------------------------------------------------------------
  li TESTNUM, 5
  la t1, st5_target
  ODD_HALF
st5_jalr:
  jalr ra, 0(t1)                  # straddles
st5_link:
  j fail
  ODD_HALF
st5_target:
  la t0, st5_link
  bne ra, t0, fail
  CHECK_ODD(st5_jalr)
  CHECK_ODD(st5_target)

  #-------------------------------------------------------------------------
  # Test 6: load-use stall while a straddling consumer waits in fetch
  #-------------------------------------------------------------------------
  li TESTNUM, 6
  la t1, tdat
  ODD_HALF
st6_lw:
  lw  a5, 0(t1)                   # straddles
  add a6, a5, a5                  # straddles, load-use stall
  addi a6, a6, 1                  # straddles
  li t0, 2 * 0x13572468 + 1
  bne a6, t0, fail
  CHECK_ODD(st6_lw)

  #-------------------------------------------------------------------------
  # Test 7: jump onto a 16-bit instruction at pc[1] = 1, then 32/16/32 mixing
  #-------------------------------------------------------------------------
  li TESTNUM, 7
  li a0, 0
  j st7_target
  ODD_HALF
st7_target:
  RVC(c.addi a0, 1)               # upper half of a word
  addi a0, a0, 0x100              # aligned 32-bit
  RVC(c.addi a0, 2)               # lower half
  addi a0, a0, 0x200              # straddles (upper half was buffered)
  RVC(c.addi a0, 4)
  RVC(c.addi a0, 8)
  li t0, 0x30f
  bne a0, t0, fail
  CHECK_ODD(st7_target)

  #-------------------------------------------------------------------------
  # Test 8: taken 32-bit branch whose target straddles and is itself a branch
  #-------------------------------------------------------------------------
  li TESTNUM, 8
  li a1, 1
  beq a1, a1, st8_b1
  j fail
  ODD_HALF
st8_b1:
  bne a1, zero, st8_b2            # straddles
  j fail
  ODD_HALF
st8_b2:
  addi a1, a1, 1                  # straddles
  li t0, 2
  bne a1, t0, fail
  CHECK_ODD(st8_b1)
  CHECK_ODD(st8_b2)

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA
tdat: .word 0x13572468

RVTEST_DATA_END
