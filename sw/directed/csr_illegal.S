// Accessing a CSR that does not exist raises an illegal-instruction exception.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    csrr t1, 0x7C0
    FAIL
    .align 2
handler:
    csrr t0, mcause
    li   t1, 2
    bne  t0, t1, 1f
    PASS
1:  FAIL
    FINISH
