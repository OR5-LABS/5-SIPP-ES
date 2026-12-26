// LR, SC and AMO on a misaligned address trap: cause 4 for LR, 6 for SC/AMO, mtval = address,
// memory unchanged.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   s0, DRAM
    li   s3, 0x11223344
    sw   s3, 0(s0)
    sw   s3, 4(s0)
    li   s1, 0
    li   a1, -1
    addi a2, s0, 2
    li   s4, 4
    lr.w a3, (a2)
    li   s4, 6
    sc.w a3, a1, (a2)
    amoadd.w a3, a1, (a2)
    addi a2, s0, 1
    amoswap.w a3, a1, (a2)
    li   t0, 4
    bne  s1, t0, 1f
    lw   t0, 0(s0)
    bne  t0, s3, 1f
    lw   t0, 4(s0)
    bne  t0, s3, 1f
    PASS
    .align 2
handler:
    csrr t0, mcause
    bne  t0, s4, 1f
    csrr t0, mtval
    bne  t0, a2, 1f
    addi s1, s1, 1
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
1:  FAIL
    FINISH
