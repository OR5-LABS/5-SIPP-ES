// mcycle and mcycleh are writable, and the low half carries into the high half.
#include "test.h"
_start:
    csrw mcycle, x0
    li   t0, 0x1234
    csrw mcycleh, t0
    csrr t1, mcycleh
    bne  t1, t0, 1f
    li   t0, -16
    csrw mcycle, t0
    csrr t1, mcycle
    bltu t1, t0, 1f
    .rept 20
    nop
    .endr
    csrr t1, mcycleh
    li   t0, 0x1235
    bne  t1, t0, 1f
    PASS
1:  FAIL
    FINISH
