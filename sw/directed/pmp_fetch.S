// U-mode must not execute from memory without X permission. "secret" is in a region
// that U-mode may read but not execute.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    la   t0, secret
    srli t0, t0, 2
    ori  t0, t0, 7             // NAPOT 64 bytes
    csrw pmpaddr0, t0
    li   t0, 0x3FFFFFFF
    csrw pmpaddr7, t0
    li   t0, 0x19              // R only
    csrw pmpcfg0, t0
    li   t0, 0x1F000000
    csrw pmpcfg1, t0
    li   t0, 0x1800
    csrc mstatus, t0
    la   t0, secret
    csrw mepc, t0
    li   s1, 0
    mret
    .align 6
secret:
    li   s1, 1                 // must never run
    ecall
    .align 6
handler:
    csrr t0, mcause
    li   t1, 1                 // instruction access fault
    bne  t0, t1, 1f
    bnez s1, 1f
    csrr t0, mtval
    la   t1, secret
    bne  t0, t1, 1f
    PASS
1:  FAIL
    FINISH
