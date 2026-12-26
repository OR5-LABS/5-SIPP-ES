// A timer interrupt must be taken while the core sits in "1: j 1b".
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t1, 0x0200BFF8
    lw   t2, 0(t1)
    addi t2, t2, 200
    li   t1, 0x02004000
    sw   t2, 0(t1)
    sw   x0, 4(t1)
    li   t0, 0x80
    csrw mie, t0
    csrsi mstatus, 8
idle:
    j    idle
    .align 2
handler:
    csrr t0, mcause
    li   t1, 0x80000007
    bne  t0, t1, 1f
    csrr t0, mepc
    la   t1, idle
    bne  t0, t1, 1f
    PASS
1:  FAIL
    FINISH
