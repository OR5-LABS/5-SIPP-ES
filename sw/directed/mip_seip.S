// mip.SEIP is writable by M-mode (it is ORed with the external line) and raises an SEI in S.
#include "test.h"
_start:
    li   t0, 0x200
    csrs mip, t0
    csrr t1, mip
    and  t1, t1, t0
    beqz t1, 1f
    csrc mip, t0
    csrr t1, mip
    and  t1, t1, t0
    bnez t1, 1f
    PASS
1:  FAIL
    FINISH
