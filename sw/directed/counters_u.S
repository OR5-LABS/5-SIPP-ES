// cycle/instret from U-mode: illegal unless mcounteren and scounteren enable them.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t0, 0x3FFFFFFF
    csrw pmpaddr7, t0
    li   t0, 0x1F000000
    csrw pmpcfg1, t0
    li   s1, 0
    li   s2, 0
    li   s3, 0
    li   t0, 0x1800
    csrc mstatus, t0
    la   t0, user1
    csrw mepc, t0
    mret
user1:
    csrr t1, instret           // disabled: must trap (1)
    ecall                      // handler enables mcounteren only
    csrr t1, instret           // still disabled for U: must trap (2)
    ecall                      // handler enables scounteren too
    csrr t1, instret
    csrr t2, instret
    sub  t2, t2, t1
    li   t1, 1
    bne  t2, t1, 9f
    csrr t1, cycle
    csrr t2, cycle
    beq  t1, t2, 9f
    li   s2, 1
9:  ecall
    .align 2
handler:
    csrr t0, mcause
    li   t1, 2
    bne  t0, t1, 1f
    addi s1, s1, 1
    j    3f
1:  addi s3, s3, 1
    li   t0, 5
    li   t1, 1
    bne  s3, t1, 2f
    csrw mcounteren, t0
    j    3f
2:  li   t1, 2
    bne  s3, t1, 4f
    csrw scounteren, t0
3:  csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
4:  li   t0, 2
    bne  s1, t0, 5f
    li   t0, 1
    bne  s2, t0, 5f
    PASS
5:  FAIL
    FINISH
