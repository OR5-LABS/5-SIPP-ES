// The watchdog resets the SoC when RSTEN is set and it is not kicked. The marker in DRAM
// survives the reset and tells the second boot from the first.
#include "test.h"
_start:
    li   s0, DRAM + 0x7F0
    li   s1, 0x5AFE5AFE
    lw   t0, 0(s0)
    beq  t0, s1, second
    sw   s1, 0(s0)
    li   t0, 0x13000000
    li   t1, 50
    sw   t1, 4(t0)             // reload
    li   t1, 5
    sw   t1, 0(t0)             // enable + reset on timeout
    li   t2, 400
1:  addi t2, t2, -1
    bnez t2, 1b
    FAIL                       // never reset
second:
    li   t0, 0x13000000
    lw   t1, 0(t0)
    bnez t1, 2f                // the watchdog itself must be reset too
    PASS
2:  FAIL
    FINISH
