// mstatus.MPP must never read back the reserved value 2.
#include "test.h"
_start:
    li   t0, 0x1800
    csrc mstatus, t0
    li   t0, 0x1000
    csrs mstatus, t0
    csrr t1, mstatus
    srli t1, t1, 11
    andi t1, t1, 3
    li   t2, 2
    bne  t1, t2, 1f
    FAIL
1:  PASS
    FINISH
