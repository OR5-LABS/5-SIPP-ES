// Fields that are not implemented read back as zero, whatever is written.
#include "test.h"
#define CHECK(csr, expected) li t0, -1; csrw csr, t0; csrr t1, csr; csrw csr, x0; li t2, expected; bne t1, t2, fail
_start:
    la   t0, handler
    csrw mtvec, t0
    li   t0, -1                // mstatus: TSR TW MPRV MPP SPP MPIE SPIE MIE SIE; no TVM, MXR, SUM: satp is 0
    csrw mie, x0
    csrw mstatus, t0
    csrr t1, mstatus
    li   t2, 0x1800
    csrw mstatus, t2
    li   t2, 0x006219AA
    bne  t1, t2, fail
    CHECK(mie,        0x00000AAA)
    CHECK(mideleg,    0x00000222)
    CHECK(medeleg,    0x000003FE)   // 1..9: what can happen below M-mode here
    CHECK(mcounteren, 0x00000005)
    CHECK(scounteren, 0x00000005)
    CHECK(satp,       0)
    CHECK(mhpmevent3, 0)
    li   t0, 0x02020202        // pmpcfg: R=0,W=1 is reserved
    csrw pmpcfg0, t0
    csrr t1, pmpcfg0
    bnez t1, fail
    li   t0, 0x7F7F7F7F        // bits 6:5 are reserved
    csrw pmpcfg0, t0
    csrr t1, pmpcfg0
    li   t2, 0x1F1F1F1F
    bne  t1, t2, fail
    csrr t1, mhpmcounter3      // event 0 = no event: the counter must not count
    csrr t2, mhpmcounter3
    bne  t1, t2, fail
    PASS
    .align 2
handler:
fail: FAIL
    FINISH
