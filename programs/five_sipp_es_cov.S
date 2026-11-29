# ============================================================================
# programs/five_sipp_es_cov.S — Directed RTL Coverage Closure for 5-SIPP-ES
# Targets:
#   - five_sipp_es_core: 5-stage pipeline, forwarding, stalls, DIV overflow
#   - five_sipp_es_csr: Machine and Supervisor CSRs, HPM counters/events, PMP
#   - five_sipp_es_decode: Illegal instruction traps across funct3/funct7
#   - five_sipp_es_soc: DRAM, UART, TRNG, Keccak, GPIO, PWM, WDT, SPI
# ============================================================================
.section .text.init, "ax"
.globl _start

_start:
    # 1. Set mtvec to trap_handler
    la      t0, trap_handler
    csrw    mtvec, t0

    # 2. Store and load DRAM (0x8000_1000)
    li      s0, 0x80001000
    li      t1, 0xDEADBEEF
    sw      t1, 0(s0)
    lw      t2, 0(s0)
    sh      t1, 4(s0)
    sb      t1, 6(s0)
    lh      t3, 4(s0)
    lbu     t4, 6(s0)

    # 3. Peripheral MMIO accesses
    # UART TX @ 0x1000_0000
    li      s1, 0x10000000
    li      t0, 0x41            # 'A'
    sb      t0, 0(s1)
    lb      t0, 0(s1)           # status read

    # TRNG @ 0x3000_1000: read random and write seeds (0 and non-zero)
    li      s2, 0x30001000
    lw      t0, 0(s2)
    sw      zero, 4(s2)         # seed = 0 -> converts to 1
    li      t0, 0x12345678
    sw      t0, 4(s2)           # non-zero seed

    # Keccak @ 0x3000_0000
    li      s3, 0x30000000
    sw      t1, 0(s3)
    lw      t0, 0(s3)

    # CLINT @ 0x0200_0000: msip, mtime, mtimeh
    li      s4, 0x02000000
    li      t0, 1
    sw      t0, 0(s4)           # msip
    sw      zero, 0(s4)
    li      t0, 0x0200BFF8
    sw      zero, 0(t0)         # mtime low
    sw      zero, 4(t0)         # mtime high
    lw      zero, 4(t0)         # read mtime high

    # PLIC Supervisor registers @ 0x0C00_0000
    li      s5, 0x0C002080
    li      t0, 0xFF
    sw      t0, 0(s5)           # enab_s
    lw      zero, 0(s5)
    li      s5, 0x0C201000
    sw      t0, 0(s5)           # th_s
    lw      zero, 0(s5)
    sw      zero, 4(s5)         # complete_s
    lw      zero, 4(s5)         # claim_s

    # WDT clear fired @ 0x1300_0010
    li      s5, 0x13000010
    li      t0, 1
    sw      t0, 0(s5)

    # PWM prescaler @ 0x1200_0004
    li      s5, 0x12000004
    li      t0, 10
    sw      t0, 0(s5)

    # 4. Machine and Supervisor CSR sweeps
    csrr    t0, mcycle
    csrr    t0, mcycleh
    csrr    t0, minstret
    csrr    t0, minstreth
    csrr    t0, mvendorid
    csrr    t0, marchid
    csrr    t0, mhartid

    li      t0, 0x100
    csrw    mcycle, t0
    csrw    mcycleh, zero
    csrw    minstret, t0
    csrw    minstreth, zero
    li      t0, 0x12345678
    csrw    mcause, t0
    csrw    mtval, t0

    # Supervisor / PMP CSRs (stval: 0x143, pmpcfg1: 0x3A1, pmpaddr0..7)
    csrw    0x143, t0           # stval
    csrr    t0, 0x143
    csrw    0x3A1, t0           # pmpcfg1
    csrr    t0, 0x3A1

    # pmpaddr0..7 (0x3B0..0x3B7)
    li      t0, 0x1000
    csrw    0x3B0, t0
    csrw    0x3B1, t0
    csrw    0x3B2, t0
    csrw    0x3B3, t0
    csrw    0x3B4, t0
    csrw    0x3B5, t0
    csrw    0x3B6, t0
    csrw    0x3B7, t0
    csrr    t0, 0x3B0
    csrr    t0, 0x3B1
    csrr    t0, 0x3B2
    csrr    t0, 0x3B3
    csrr    t0, 0x3B4
    csrr    t0, 0x3B5
    csrr    t0, 0x3B6
    csrr    t0, 0x3B7

    # HPM counters and events (0x323..0x326, 0xB03..0xB06, 0xB83..0xB86)
    li      t1, 1
    csrw    0x323, t1
    csrw    0x324, t1
    csrw    0x325, t1
    csrw    0x326, t1
    csrw    0xB03, t0
    csrw    0xB04, t0
    csrw    0xB05, t0
    csrw    0xB06, t0
    csrw    0xB83, t0
    csrw    0xB84, t0
    csrw    0xB85, t0
    csrw    0xB86, t0
    csrr    t0, 0x323
    csrr    t0, 0x324
    csrr    t0, 0x325
    csrr    t0, 0x326
    csrr    t0, 0xB03
    csrr    t0, 0xB04
    csrr    t0, 0xB05
    csrr    t0, 0xB06
    csrr    t0, 0xB83
    csrr    t0, 0xB84
    csrr    t0, 0xB85
    csrr    t0, 0xB86

    # 5. DIV / REM signed overflow: 0x80000000 / -1
    li      t0, 0x80000000
    li      t1, -1
    div     t2, t0, t1
    rem     t3, t0, t1

    # 6. Branch conditions (beq, bne, blt, bge, bltu, bgeu)
    li      t0, 10
    li      t1, 20
    bge     t0, t1, 1f
    bge     t1, t0, 1f
1:
    bltu    t0, t1, 2f
    bltu    t1, t0, 2f
2:
    bgeu    t1, t0, 3f
    bgeu    t0, t1, 3f
3:

    # 7. Illegal instructions to hit all decoder illegal branches
    .word   0x00007003          # OP_LOAD invalid funct3=7
    .word   0x00007023          # OP_STORE invalid funct3=7
    .word   0x00002063          # OP_BRANCH invalid funct3=2
    .word   0x00001067          # OP_JALR invalid funct3=1
    .word   0x02001013          # OP_OP_IMM SLLI invalid funct7=1
    .word   0x02005013          # OP_OP_IMM SRLI invalid funct7=1
    .word   0x04000033          # OP_OP invalid funct7=2
    .word   0x00004073          # OP_SYSTEM invalid funct3=4
    .word   0x0000200F          # OP_FENCE invalid funct3=2
    .word   0x0000007F          # Unknown opcode 0x7F

    # 8. Zcb compressed instructions
    li      a0, 0x55AA
    .short  0x9C61              # c.zext.b a0
    .short  0x9C65              # c.sext.b a0
    .short  0x9C69              # c.zext.h a0
    .short  0x9C6D              # c.sext.h a0
    .short  0x9C75              # c.not a0
    li      a1, 3
    .short  0x9C5D              # c.mul a0, a1

    # 9. PASS: write 1 to tohost (0x2000_0000)
    li      t0, 0x20000000
    li      t1, 1
    sw      t1, 0(t0)

spin:
    j       spin

fail:
    li      t0, 0x20000000
    li      t1, 2
    sw      t1, 0(t0)
2:  j       2b

.align 2
trap_handler:
    csrr    t4, mcause
    bltz    t4, is_irq
    csrr    t5, mepc
    addi    t5, t5, 4
    csrw    mepc, t5
    mret
is_irq:
    csrw    mie, zero
    mret
