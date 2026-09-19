# See LICENSE for license details.
#*****************************************************************************
# cjump.S
#-----------------------------------------------------------------------------
# Compressed control transfers: C.BEQZ/C.BNEZ taken and not taken, forward
# and backward; C.J forward and backward; C.JAL/C.JALR link values (pc + 2)
# from both halves of a word; C.JR; and a 32-bit JAL link value from
# pc[1] = 1 (pc + 4).

#include "riscv_test.h"
#include "test_macros.h"
#include "rvc_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN
  .option norvc
  .option norelax

  #-------------------------------------------------------------------------
  # Test 2: backward C.BNEZ loop
  #-------------------------------------------------------------------------
  li TESTNUM, 2
  RVC(c.li a0, 0)
  RVC(c.li a1, 5)
cj2_loop:
  RVC(c.addi a0, 2)
  RVC(c.addi a1, -1)
  RVC(c.bnez a1, cj2_loop)
  li t0, 10
  bne a0, t0, fail

  #-------------------------------------------------------------------------
  # Test 3: forward C.BEQZ/C.BNEZ, taken and not taken
  #-------------------------------------------------------------------------
  li TESTNUM, 3
  RVC(c.li a0, 0)
  RVC(c.li a1, 1)
  RVC(c.beqz a1, cj3_a)           # not taken
  RVC(c.addi a0, 1)
cj3_a:
  RVC(c.li a1, 0)
  RVC(c.beqz a1, cj3_b)           # taken forward
  RVC(c.addi a0, 4)               # skipped
  RVC(c.addi a0, 4)               # skipped
cj3_b:
  RVC(c.bnez a1, cj3_c)           # not taken
  RVC(c.bnez a0, cj3_d)           # taken forward
cj3_c:
  j fail
cj3_d:
  li t0, 1
  bne a0, t0, fail

  #-------------------------------------------------------------------------
  # Test 4: C.J forward and backward
  #-------------------------------------------------------------------------
  li TESTNUM, 4
  RVC(c.li a0, 0)
  RVC(c.j cj4_fwd)
  j fail
cj4_back:
  RVC(c.addi a0, 2)
  RVC(c.j cj4_done)
  j fail
cj4_fwd:
  RVC(c.addi a0, 1)
  RVC(c.j cj4_back)               # backward
  j fail
cj4_done:
  li t0, 3
  bne a0, t0, fail

  #-------------------------------------------------------------------------
  # Test 5: C.JAL from the lower and the upper half of a word: ra = pc + 2
  #-------------------------------------------------------------------------
  li TESTNUM, 5
  RVC(c.li a0, 0)
  EVEN_HALF
cj5_jal0:
  RVC(c.jal cj_sub)               # lower half
cj5_ret0:
  la t0, cj5_ret0
  bne ra, t0, fail
  ODD_HALF
cj5_jal1:
  RVC(c.jal cj_sub)               # upper half
cj5_ret1:
  la t0, cj5_ret1
  bne ra, t0, fail
  li t0, 2
  bne a0, t0, fail
  CHECK_EVEN(cj5_jal0)
  CHECK_ODD(cj5_jal1)

  #-------------------------------------------------------------------------
  # Test 6: C.JALR from both halves: ra = pc + 2; C.JR returns
  #-------------------------------------------------------------------------
  li TESTNUM, 6
  RVC(c.li a0, 0)
  la t1, cj_sub
  EVEN_HALF
cj6_jalr0:
  RVC(c.jalr t1)                  # lower half
cj6_ret0:
  la t0, cj6_ret0
  bne ra, t0, fail
  ODD_HALF
cj6_jalr1:
  RVC(c.jalr t1)                  # upper half
cj6_ret1:
  la t0, cj6_ret1
  bne ra, t0, fail
  li t0, 2
  bne a0, t0, fail
  CHECK_EVEN(cj6_jalr0)
  CHECK_ODD(cj6_jalr1)

  #-------------------------------------------------------------------------
  # Test 7: 32-bit JAL at pc[1] = 1 (straddling): ra = pc + 4
  #-------------------------------------------------------------------------
  li TESTNUM, 7
  RVC(c.li a0, 0)
  ODD_HALF
cj7_jal:
  jal ra, cj_sub                  # straddles
cj7_ret:
  la t0, cj7_ret
  bne ra, t0, fail
  li t0, 1
  bne a0, t0, fail
  CHECK_ODD(cj7_jal)

  #-------------------------------------------------------------------------
  # Test 8: C.MV/C.ADD/C.JR with a computed target
  #-------------------------------------------------------------------------
  li TESTNUM, 8
  la t1, cj8_t
  RVC(c.li a0, 0)
  RVC(c.mv a1, t1)
  RVC(c.li a2, 0)
  RVC(c.add a1, a2)
  RVC(c.jr a1)
  j fail
  ODD_HALF
cj8_t:
  RVC(c.addi a0, 7)
  li t0, 7
  bne a0, t0, fail
  CHECK_ODD(cj8_t)

  TEST_PASSFAIL

  # subroutine: a0 += 1, return with C.JR
cj_sub:
  RVC(c.addi a0, 1)
  RVC(c.jr ra)

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN

  TEST_DATA

RVTEST_DATA_END
