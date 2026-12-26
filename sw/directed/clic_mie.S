// In M-mode a CLIC interrupt must wait while mstatus.MIE = 0 (critical sections).
#include "test.h"
_start:
    li   t0, DRAM
    csrw 0x307, t0
    la   t1, handler
    sw   t1, 8(t0)
    li   t0, 0x03000808
    li   t1, 1
    sw   t1, 0(t0)
    li   t0, 0x03000408
    sw   t1, 0(t0)
    li   s1, 0
    csrci mstatus, 8           // critical section
    li   s0, 0x03000008
    sw   t1, 0(s0)
    .rept 12
    nop
    .endr
    bnez s1, 1f                // ran inside the critical section
    csrsi mstatus, 8
    .rept 12
    nop
    .endr
    beqz s1, 1f                // must run now
    PASS
    .align 2
handler:
    li   s1, 1
    mret
1:  FAIL
    FINISH
