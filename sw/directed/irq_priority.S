// Simultaneous interrupts: MEI, MSI, MTI, SEI, SSI, STI, in that order; machine-level ones
// before delegated ones. Each handler entry records its cause and disables that source.
#include "test.h"
_start:
    la   t0, mh
    csrw mtvec, t0
    la   t0, sh
    csrw stvec, t0
    li   t0, 0x3FFFFFFF
    csrw pmpaddr7, t0
    li   t0, 0x1F000000
    csrw pmpcfg1, t0
    li   s0, DRAM              // log
    // MEI: PLIC source 3 (software inject bit 0) to the M context
    li   t0, 0x0C000000
    li   t1, 1
    sw   t1, 0x0C(t0)
    li   t2, 0x0C002000
    li   t1, 8
    sw   t1, 0(t2)
    li   t0, 0x20002000
    li   t1, 1
    sw   t1, 0(t0)
    li   t0, 0x02000000        // MSI
    sw   t1, 0(t0)
    li   t0, 0x02004000        // MTI
    sw   x0, 0(t0)
    sw   x0, 4(t0)
    li   t0, 0x222             // SEI, STI, SSI raised by software
    csrw mip, t0
    // round 1: nothing delegated, all six at machine level
    csrw mideleg, x0
    li   t0, 0xAAA
    csrw mie, t0
    csrsi mstatus, 8
    .rept 8
    nop
    .endr
    csrci mstatus, 8
    // round 2: supervisor ones delegated, taken from U-mode
    li   t0, 0x222
    csrw mideleg, t0
    li   t0, 0xAAA
    csrw mie, t0
    csrw mstatus, x0
    la   t0, user
    csrw mepc, t0
    mret
user:
    .rept 8
    nop
    .endr
    li   s0, DRAM
    la   s1, expect
    li   t2, 12
1:  lw   t0, 0(s0)
    lw   t1, 0(s1)
    bne  t0, t1, fail
    addi s0, s0, 4
    addi s1, s1, 4
    addi t2, t2, -1
    bnez t2, 1b
    PASS
fail: FAIL
    .align 2
mh: csrr t0, mcause
    bgez t0, fail
    andi t0, t0, 31
    sw   t0, 0(s0)
    addi s0, s0, 4
    li   t1, 1
    sll  t1, t1, t0
    csrc mie, t1               // this source is done
    mret
    .align 2
sh: csrr t0, scause
    andi t0, t0, 31
    addi t1, t0, 0x100         // mark: taken in S
    sw   t1, 0(s0)
    addi s0, s0, 4
    li   t1, 1
    sll  t1, t1, t0
    csrc sie, t1
    sret
    .align 2
expect:
    .word 11, 3, 7, 9, 1, 5
    .word 11, 3, 7, 0x109, 0x101, 0x105
    FINISH
