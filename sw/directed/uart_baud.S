// The 16-bit baud divisor (UART + 8) reads back what was written.
#include "test.h"
_start:
    li   s0, 0x10000000
    li   t0, 0x1234
    sw   t0, 8(s0)
    lw   t1, 8(s0)
    beq  t0, t1, 1f
    FAIL
1:  PASS
    FINISH
