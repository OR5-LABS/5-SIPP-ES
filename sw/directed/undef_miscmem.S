// The MISC-MEM opcode holds FENCE (funct3 = 0) and FENCE.I (funct3 = 1). Every other funct3 is reserved
// or belongs to an extension this core does not have, such as the cache-block instructions, and raises an
// illegal-instruction exception in every mode. The unused fields of FENCE and FENCE.I are ignored.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t0, 0x3FFFFFFF         // S and U may execute everywhere
    csrw pmpaddr0, t0
    li   t0, 0x1F
    csrw pmpcfg0, t0
    csrw medeleg, x0
    csrw mideleg, x0
    csrw mie, x0
    li   s1, 0x1800             // MPP: M, then S, then U
mode:
    la   s0, codes              // the next code that must trap
    li   t0, 0x1800
    csrc mstatus, t0
    csrs mstatus, s1
    csrw mepc, s0
    li   a1, 0x80000400         // an address in memory for the cache-block codes
    li   t0, 0x5A5A5A5A
    sw   t0, 0(a1)
    mret
    .align 2
codes:
    .word 0x0005A00F            // cbo.inval (a1)
    .word 0x0015A00F            // cbo.clean (a1)
    .word 0x0025A00F            // cbo.flush (a1)
    .word 0x0045A00F            // cbo.zero (a1)
    .word 0x0000200F            // funct3 = 2 .. 7, the other fields zero
    .word 0x0000300F
    .word 0x0000400F
    .word 0x0000500F
    .word 0x0000600F
    .word 0x0000700F
    .word 0xFFFFFF8F            // funct3 = 7, the other fields all ones
    .word 0xFFFFAF8F            // funct3 = 2, the other fields all ones
legal:
    fence
    .word 0x0100000F            // PAUSE
    .word 0x8330000F            // FENCE.TSO
    .word 0xFFFF8F8F            // FENCE with every other field all ones
    fence.i
    .word 0xFFFF9F8F            // FENCE.I with every other field all ones
last:
    ecall
wrong:
    FAIL
    .align 2
handler:
    csrr t0, mcause
    li   t1, 2
    bne  t0, t1, 1f
    la   t1, legal
    bgeu s0, t1, wrong
    csrr t0, mepc
    bne  t0, s0, wrong          // the code itself, not one behind it
    lw   t1, 0(s0)
    csrr t0, mtval
    bne  t0, t1, wrong
    addi s0, s0, 4
    csrw mepc, s0
    mret
1:  srli t1, s1, 11             // the ECALL at the end: cause 8 + mode
    addi t1, t1, 8
    bne  t0, t1, wrong
    csrr t0, mepc
    la   t1, last
    bne  t0, t1, wrong
    la   t1, legal
    bne  s0, t1, wrong          // every code before `legal` has trapped
    li   t0, 0x5A5A5A5A         // and none of them changed memory
    lw   t1, 0(a1)
    bne  t0, t1, wrong
    li   t0, 0x1800             // next mode: 11 -> 01 -> 00
    beq  s1, t0, 2f
    beqz s1, 3f
    li   s1, 0
    j    mode
2:  li   s1, 0x800
    j    mode
3:  PASS
    FINISH
