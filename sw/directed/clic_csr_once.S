// A CLIC interrupt accepted on a CSR instruction: the instruction must take effect once.
// mscratch counts with csrrs/csrrw swaps; a repeated swap corrupts the pair.
#include "test.h"
_start:
    li   t0, DRAM
    csrw 0x307, t0             // mtvt
    la   t1, handler
    sw   t1, 8(t0)             // vector for id 2
    li   t0, 0x03000808
    li   t1, 1
    sw   t1, 0(t0)             // level 1
    li   t0, 0x03000408
    sw   t1, 0(t0)             // enable
    csrsi mstatus, 8
    li   s0, 0x03000008        // pending bit of id 2
    li   a1, 111
    li   a2, 222
    csrw mscratch, a2
    li   s1, 0
    li   t1, 1
    sw   t1, 0(s0)             // raise: accepted on one of the next instructions
    csrrw a1, mscratch, a1
    csrrw a1, mscratch, a1
    csrrw a1, mscratch, a1
    csrrw a1, mscratch, a1
    csrrw a1, mscratch, a1
    csrrw a1, mscratch, a1
    csrrw a1, mscratch, a1
    csrrw a1, mscratch, a1
    beqz s1, 1f                // the handler must have run
    li   t1, 111               // 8 swaps: back where it started
    bne  a1, t1, 1f
    PASS
    .align 2
handler:
    li   s1, 1
    mret
1:  FAIL
    FINISH
