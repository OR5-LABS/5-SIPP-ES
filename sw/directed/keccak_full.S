// Keccak-f[1600] of the all-zero state: all 25 lanes, not just the first word. The expected
// values come from a Python model that also reproduces hashlib's SHA3-256.
#include "test.h"
_start:
    li   s0, 0x30000000
    li   t1, 0
    li   t2, 200
1:  add  t3, s0, t1
    sw   x0, 0(t3)
    addi t1, t1, 4
    bne  t1, t2, 1b
    li   t0, 1
    sw   t0, 0x100(s0)
2:  lw   t0, 0x104(s0)
    andi t0, t0, 1
    bnez t0, 2b
    la   s1, expect
    li   t1, 0
3:  add  t3, s0, t1
    lw   t4, 0(t3)
    add  t3, s1, t1
    lw   t5, 0(t3)
    bne  t4, t5, 4f
    addi t1, t1, 4
    bne  t1, t2, 3b
    PASS
4:  FAIL
    FINISH
    .align 2
expect:
    .word 0x40e1dde7, 0xf1258f79
    .word 0x33c0478a, 0x84d5ccf9
    .word 0xa65aa9ee, 0xd598261e
    .word 0x6f80494d, 0xbd154730
    .word 0x6253d057, 0x8b284e05
    .word 0x7f8e6fd4, 0xff97a42d
    .word 0xa44647c4, 0x90fee5a0
    .word 0xd6192e76, 0x8c5bda0c
    .word 0x1b19059c, 0xad30a6f7
    .word 0xd08ffc64, 0x30935ab7
    .word 0x2317d635, 0xeb5aa93f
    .word 0x0d712103, 0xa9a6e626
    .word 0xdbcf555f, 0x81a57c16
    .word 0x0347c826, 0x43b831cd
    .word 0x11a5569f, 0x01f22f1a
    .word 0x21d9ae61, 0x05e5635a
    .word 0x8cc970f2, 0x64befef2
    .word 0x7bc46611, 0x61367095
    .word 0x4fd00ecb, 0xb87c5a55
    .word 0x1ccf32c8, 0x8c3ee88a
    .word 0xae3a2614, 0x940c7922
    .word 0xa2c509e4, 0x1841f924
    .word 0xe70465c2, 0x16f53526
    .word 0x7f30a13b, 0x75f644e9
    .word 0x5ceca249, 0xeaf1ff7b
