// A 32-bit instruction whose second half lies in a non-executable word must fault, with
// mtval pointing at that half.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    la   t0, prot
    srli t0, t0, 2
    ori  t0, t0, 7
    csrw pmpaddr0, t0
    li   t0, 0x3FFFFFFF
    csrw pmpaddr7, t0
    li   t0, 0x19
    csrw pmpcfg0, t0
    li   t0, 0x1F000000
    csrw pmpcfg1, t0
    li   t0, 0x1800
    csrc mstatus, t0
    la   t0, span
    csrw mepc, t0
    li   s1, 0
    mret
    .align 6
    .space 62
span:                          // 32-bit instruction at offset 62: spans into "prot"
    .half 0x0493               // li s1, 1 = 0x00100493
prot:
    .half 0x0010
    .option rvc
    c.ebreak
    .option norvc
    .align 6
handler:
    csrr t0, mcause
    li   t1, 1
    bne  t0, t1, 1f
    bnez s1, 1f
    csrr t0, mtval
    la   t1, prot
    bne  t0, t1, 1f
    PASS
1:  FAIL
    FINISH
