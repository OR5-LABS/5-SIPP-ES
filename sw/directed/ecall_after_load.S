// ECALL from U-mode right behind a load that waits for memory: the trap must be taken
// once. mcause = 8 and mstatus.MPP = U.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t0, -1
    csrw pmpaddr7, t0
    li   t0, 0x1F000000
    csrw pmpcfg1, t0
    li   t0, 0x1800
    csrc mstatus, t0
    la   t0, user
    csrw mepc, t0
    li   s0, DRAM
    mret
user:
    lw   a1, 0(s0)
    ecall
    nop
    .align 2
handler:
    csrr t0, mcause
    li   t1, 8
    bne  t0, t1, 1f
    csrr t0, mstatus
    li   t1, 0x1800
    and  t0, t0, t1
    bnez t0, 1f
    PASS
1:  FAIL
    FINISH
