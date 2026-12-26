// Interrupts to a more privileged mode ignore that mode's enable bit: machine interrupts
// are taken in U and S although mstatus.MIE = 0, delegated ones in U although SIE = 0; in
// S they wait for SIE.
#include "test.h"
#define MSIP 0x02000000
_start:
    la   t0, mh
    csrw mtvec, t0
    la   t0, sh
    csrw stvec, t0
    li   t0, 0x3FFFFFFF
    csrw pmpaddr7, t0
    li   t0, 0x1F000000
    csrw pmpcfg1, t0
    li   s1, 0                 // machine software interrupts taken
    li   s2, 0                 // supervisor software interrupts taken
    li   t0, 0x0A              // MSIE | SSIE
    csrw mie, t0
    li   t0, 2
    csrw mideleg, t0
    csrw mstatus, x0           // MIE = SIE = 0, MPP = U
    li   s4, MSIP
    li   t1, 1
    sw   t1, 0(s4)
    .rept 8
    nop
    .endr
    bnez s1, fail              // M-mode with MIE = 0: must wait
    la   t0, u1
    csrw mepc, t0
    mret
u1: .rept 8                    // U-mode: MSI must be taken here
    nop
    .endr
    li   t0, 1
    bne  s1, t0, fail
    li   a7, 1
    ecall                      // -> M: raise SSIP, continue in U
    .rept 8
    nop
    .endr
    li   t0, 1
    bne  s2, t0, fail          // delegated SSI taken in U with SIE = 0
    li   a7, 2
    ecall                      // -> M: raise SSIP, continue in S with SIE = 0
    .rept 8
    nop
    .endr
    li   t0, 1
    bne  s2, t0, fail          // S with SIE = 0: must wait
    csrsi sstatus, 2
    .rept 8
    nop
    .endr
    li   t0, 2
    bne  s2, t0, fail
    csrci sstatus, 2
    li   t1, 1
    sw   t1, 0(s4)             // MSI in S with MIE = 0
    .rept 8
    nop
    .endr
    li   t0, 2
    bne  s1, t0, fail
    PASS
fail: FAIL
    .align 2
sh: csrci sip, 2
    addi s2, s2, 1
    csrr t0, scause
    li   t1, 0x80000001
    bne  t0, t1, fail
    sret
    .align 2
mh: csrr t0, mcause
    bltz t0, 1f
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    csrsi mip, 2
    li   t0, 2
    bne  a7, t0, 2f
    li   t0, 0x1800
    csrc mstatus, t0
    li   t0, 0x0800            // MPP = S
    csrs mstatus, t0
2:  mret
1:  li   t1, 0x80000003
    bne  t0, t1, fail
    sw   x0, 0(s4)
    addi s1, s1, 1
    mret
    FINISH
