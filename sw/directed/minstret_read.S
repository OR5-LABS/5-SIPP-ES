// Every retired instruction counts, including the one that reads minstret.
#include "test.h"
_start:
    csrr a1, minstret
    csrr a2, minstret
    sub  a3, a2, a1
    li   t1, 1
    beq  a3, t1, 1f
    FAIL
1:  PASS
    FINISH
