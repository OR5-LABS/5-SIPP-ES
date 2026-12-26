// A NAPOT region covers its whole size: here 4 KB at 0x8000_0000, read-only for U.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t0, (DRAM >> 2) | 0x1FF
    csrw pmpaddr0, t0
    li   t0, 0x3FFFFFFF
    csrw pmpaddr7, t0
    li   t0, 0x19              // entry 0: NAPOT, R only
    csrw pmpcfg0, t0
    li   t0, 0x1F000000        // entry 7: everything else RWX
    csrw pmpcfg1, t0
    li   t0, 0x1800
    csrc mstatus, t0
    la   t0, user
    csrw mepc, t0
    li   s1, 0
    mret
user:
    li   s0, DRAM
    sw   x0, 0(s0)             // must fault (start of the region)
    li   s0, DRAM + 0xFFC
    sw   x0, 0(s0)             // must fault (last word of the region)
    li   s0, DRAM + 0x1000
    sw   x0, 0(s0)             // outside: allowed
    ecall
    .align 2
handler:
    csrr t0, mcause
    li   t1, 8
    beq  t0, t1, 2f
    addi s1, s1, 1
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
2:  li   t1, 2
    bne  s1, t1, 1f
    PASS
1:  FAIL
    FINISH
