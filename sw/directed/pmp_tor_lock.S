// A locked TOR entry also locks the pmpaddr register below it (its lower bound).
#include "test.h"
_start:
    li   t0, 0x20000400
    csrw pmpaddr0, t0
    li   t0, 0x20000800
    csrw pmpaddr1, t0
    li   t0, 0x8900
    csrw pmpcfg0, t0
    li   t0, 0x20000600
    csrw pmpaddr0, t0
    csrr t1, pmpaddr0
    li   t2, 0x20000400
    beq  t1, t2, 1f
    FAIL
1:  PASS
    FINISH
