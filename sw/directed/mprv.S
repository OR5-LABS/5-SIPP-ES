// mstatus.MPRV: M-mode loads/stores use the privilege in MPP. It must exist when U-mode does.
#include "test.h"
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t0, 0x3FFFFFFF
    csrw pmpaddr0, t0
    li   t0, 0x1C              // execute only for S/U
    csrw pmpcfg0, t0
    li   s0, DRAM
    li   t0, 0x1800
    csrc mstatus, t0           // MPP = U
    li   t0, 0x20000
    csrs mstatus, t0           // MPRV = 1
    lw   a1, 0(s0)             // must fault
    csrc mstatus, t0
    FAIL
    .align 2
handler:
    csrr t0, mcause
    li   t1, 5
    bne  t0, t1, 1f
    PASS
1:  FAIL
    FINISH
