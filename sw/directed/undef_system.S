// ECALL, EBREAK, MRET, SRET and WFI have one encoding each: rd and rs1 are zero. With another value in
// one of these fields the code is no instruction and raises an illegal-instruction exception with the
// code in mtval, in every mode. SFENCE.VMA uses rs1 and rs2, but its rd is zero as well.
#include "test.h"
    .macro both w               // the code with rd = 1, rd = 31, rs1 = 1, rs1 = 31
    .word \w | 1 << 7
    .word \w | 31 << 7
    .word \w | 1 << 15
    .word \w | 31 << 15
    .endm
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
    la   s0, codes              // next code
    li   s2, 0                  // codes that trapped
enter:
    li   t0, 0x1800
    csrc mstatus, t0
    csrs mstatus, s1
    csrw mepc, s0
    la   t0, wrong              // a return that is executed ends here
    csrw sepc, t0
    mret
    .align 2
codes:
    both 0x00000073             // ECALL
    both 0x00100073             // EBREAK
    both 0x30200073             // MRET
    both 0x10200073             // SRET
    both 0x10500073             // WFI
    .word 0x12000073 | 1 << 7   // SFENCE.VMA with rd = 1
end:
    ecall
wrong:
    FAIL
    .align 2
handler:
    csrr t0, mcause
    li   t1, 2
    bne  t0, t1, 1f
    csrr t0, mepc
    bne  t0, s0, wrong          // the code itself, not one behind it
    lw   t1, 0(s0)
    csrr t0, mtval
    bne  t0, t1, wrong
    csrr t0, mstatus            // from the mode that was entered
    li   t1, 0x1800
    and  t0, t0, t1
    bne  t0, s1, wrong
    addi s2, s2, 1
    addi s0, s0, 4
    la   t0, end
    bne  s0, t0, enter
    li   t0, 21
    bne  s2, t0, wrong
    li   t0, 0x1800             // next mode: 11 -> 01 -> 00
    beq  s1, t0, 2f
    beqz s1, 3f
    li   s1, 0
    j    mode
2:  li   s1, 0x800
    j    mode
3:  PASS
1:  FAIL
    FINISH
