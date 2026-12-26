// A load directly followed by an AMO must keep its own result.
#include "test.h"
_start:
    li   s0, DRAM
    li   t0, 77
    sw   t0, 0(s0)
    li   t0, 5
    sw   t0, 4(s0)
    addi s1, s0, 4
    lw   a1, 0(s0)          // a1 = 77
    amoadd.w a2, x0, (s1)   // a2 = 5
    nop
    nop
    nop
    li   t1, 77
    beq  a1, t1, 1f
    FAIL
1:  PASS
    FINISH
