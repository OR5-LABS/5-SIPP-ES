// WFI in U-mode with no interrupt pending: with S-mode present it may not wait without a
// bound, so it is an illegal instruction, whatever mstatus.TW is. In S-mode TW decides.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t0, 0x3FFFFFFF        // S/U may execute everywhere
    csrw pmpaddr0, t0
    li   t0, 0x1F
    csrw pmpcfg0, t0
    csrw mie, x0
    li   s1, 0                 // step
    li   s2, 0                 // MPP | TW: U, TW=0
    j    enter
next:
    addi s1, s1, 1
    li   t0, 1
    li   s2, 0x200000          // U, TW=1
    beq  s1, t0, enter
    li   t0, 2
    li   s2, 0x200800          // S, TW=1
    beq  s1, t0, enter
    PASS
enter:
    li   t0, 0x201800
    csrc mstatus, t0
    csrs mstatus, s2
    la   t0, low
    csrw mepc, t0
    mret
low:
    wfi
    ecall                      // WFI completed: wrong
    .align 2
handler:
    csrr t0, mcause
    li   t1, 2
    bne  t0, t1, 1f
    csrr t0, mtval
    li   t1, 0x10500073
    bne  t0, t1, 1f
    csrr t0, mepc
    la   t1, low
    bne  t0, t1, 1f
    j    next
1:  FAIL
    FINISH
