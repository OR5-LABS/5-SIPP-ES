// A timer interrupt that becomes pending while a load waits for memory must reach the
// handler. A tight load loop makes it land in a wait cycle.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   s0, DRAM
    li   s2, 0x02000000
    li   s3, 40                // 40 interrupts at different phases
    li   t0, 0x80
    csrw mie, t0
again:
    li   t1, 0x0200BFF8
    lw   t2, 0(t1)
    addi t2, t2, 40
    add  t2, t2, s3
    li   t1, 0x02004000
    sw   t2, 0(t1)
    sw   x0, 4(t1)
    li   s4, 0
    csrsi mstatus, 8
    li   t3, 200
2:  lw   a1, 0(s0)
    lw   a2, 4(s0)
    addi t3, t3, -1
    bnez s4, 3f
    bnez t3, 2b
    FAIL                       // the handler never ran
3:  addi s3, s3, -1
    bnez s3, again
    PASS
    .align 2
handler:
    li   t0, 0x02004004
    li   s4, -1
    sw   s4, 0(t0)
    mret
    FINISH
