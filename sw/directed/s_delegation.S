// medeleg/mideleg: a U-mode ECALL and a supervisor software interrupt are delivered to
// S-mode; SRET returns to the interrupted privilege.
#include "test.h"
_start:
    la   t0, mhandler
    csrw mtvec, t0
    la   t0, shandler
    csrw stvec, t0
    li   t0, 0x3FFFFFFF
    csrw pmpaddr7, t0
    li   t0, 0x1F000000
    csrw pmpcfg1, t0
    li   t0, 0x100
    csrw medeleg, t0
    li   t0, 2
    csrw mideleg, t0
    csrw mie, t0
    li   s1, 0
    li   t0, 0x1800
    csrc mstatus, t0
    la   t0, user
    csrw mepc, t0
    mret
user:
    ecall                      // -> S (scause 8), which raises SSIP
    nop                        // SSI taken from U after SRET
    nop
    li   t0, 2
    bne  s1, t0, 1f
    li   s2, 99
    ecall                      // third entry: S forwards to M
1:  li   s2, 0
    ecall
    .align 2
shandler:
    csrr t0, scause
    bltz t0, 3f
    li   t1, 8
    bne  t0, t1, 4f
    csrr t2, sstatus
    andi t2, t2, 0x100         // SPP must be U
    bnez t2, 4f
    li   t1, 99
    beq  s2, t1, 5f
    addi s1, s1, 1
    csrr t0, sepc
    addi t0, t0, 4
    csrw sepc, t0
    csrsi sip, 2
    sret
3:  addi s1, s1, 1
    csrci sip, 2
    sret
4:  li   s2, 0
5:  ecall                      // from S: cause 9, not delegated
    .align 2
mhandler:
    csrr t0, mcause
    li   t1, 9
    bne  t0, t1, 6f
    li   t1, 99
    bne  s2, t1, 6f
    PASS
6:  FAIL
    FINISH
