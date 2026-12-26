// Common frame for the directed tests: PASS writes 1 to tohost, FAIL writes 2.
#define TOHOST 0x20000000
#define DRAM   0x80000000
#define PASS   li a0, 1; j finish_
#define FAIL   li a0, 2; j finish_
#define FINISH finish_: li t0, TOHOST; sw a0, 0(t0); 1: j 1b
    .option norvc
    .section .text
    .globl _start
