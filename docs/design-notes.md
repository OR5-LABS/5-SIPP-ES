# 5-SIPP-ES — design notes

A SystemVerilog RV32IMAC SoC with a Keccak accelerator and an int8 dot-product instruction.
Tested in simulation; CoreMark and Dhrystone run on an Arty A7-100T at 100 MHz
([fpga/arty_bench/](../fpga/arty_bench/)). Test results: [tests.md](../tests.md).

| Layer         | 5-SIPP-ES                                                          |
|---------------|----------------------------------------------------------------|
| **ISA**       | RV32IMAC, Zicsr, Zifencei, Zbb, Zcb + custom DOT8              |
| **Privilege** | M + S + U                                                      |
| **Pipeline**  | 5-stage in-order, forwarding, load-use stall                   |
| **Traps**     | medeleg/mideleg, vectored mtvec/stvec, MRET/SRET, all resolved in EX |
| **PMP**       | 8 entries, NA4/NAPOT/TOR + L; fetch, load, store, AMO; MPRV    |
| **CLINT**     | mtime, mtimecmp, msip                                          |
| **PLIC**      | 8 sources, 7 used (see the memory map), M+S contexts           |
| **Counters**  | mcycle, minstret, cycle, instret                               |
| **UART**      | synthesizable 8-N-1 + sim `$write` hook + runtime baud_div     |
| **Keccak**    | Keccak-f[1600] permutation, 24 cycles                          |
| **DOT8**      | `DOT8 rd, rs1, rs2` — signed int8x4 dot product (1/cycle, 1-cycle use delay) |
| **SVA**       | 9 procedural rules, X checks for four-state simulators         |
| **FPGA**      | SoC wrapper and benchmark SoC for the Arty A7-100T             |

## SoC

- **UART**: synthesizable 8-N-1; drives the `serial_tx` pin, samples `serial_rx`,
  has a runtime `baud_div` register, signals TX and RX interrupts
  to the PLIC, and in simulation also prints each byte with `$write`.
- **Parameters**: `five_sipp_es_soc` accepts `CLK_HZ`, `UART_BAUD`,
  `IRAM_WORDS`, `DRAM_WORDS` and `MEMFILE` (initial program for FPGA builds).
- **FPGA top-level wrapper and XDC constraints** for the Digilent Arty A7-100T.
- **FPGA support modules** ([`fpga/common/`](../fpga/common/)): reset synchronizer
  and behavioral PLL stub used by the board wrapper.
- **SVA assertions**: procedural immediate assertions on PC validity,
  x0 write integrity, redirect target, trap vector, no simultaneous read and
  write, byte-enable legality, privilege-bit legality, and a register write
  at least every 50,000 cycles. The checks for X act in four-state simulators.
- **CI**: `run_tests.sh` on every push to `main`, [`.github/workflows/ci.yml`](../.github/workflows/ci.yml).

## Keccak accelerator

- [five_sipp_es_keccak.sv](../rtl/soc/five_sipp_es_keccak.sv) — Keccak-f[1600] permutation
  (1 round / cycle, 24 cycles per call), the permutation under SHA-3 and
  SHAKE, which ML-KEM and ML-DSA use. `sw/directed/keccak_full.S` checks all 25
  lanes of `Keccak-f[1600](0)`; lane 0 is `0xF1258F79_40E1DDE7`.
- [five_sipp_es_prng.sv](../rtl/soc/five_sipp_es_prng.sv) — deterministic LFSR with a fixed
  reset value, for reproducible simulation; software can write a new seed. Keys come from an
  external entropy source.

## DOT8 instruction

One custom instruction:

```
DOT8 rd, rs1, rs2     funct7=0000000, funct3=000, opcode=0001011 (CUSTOM-0)
```

`rd = sum_i (sext8(rs1[i]) * sext8(rs2[i]))` for i = 0..3.  It computes a
signed int8×4 dot product, the inner step of INT8-quantized neural networks. The
products are registered at the end of EX and summed in MEM
([five_sipp_es_core.sv](../rtl/core/five_sipp_es_core.sv)); one can start every cycle and a direct
user waits one cycle. Decoded by
[five_sipp_es_decode.sv](../rtl/core/five_sipp_es_decode.sv).

## Layout

```
5-SIPP-ES/
├── rtl/
│   ├── core/    five_sipp_es_pkg.sv, alu, regfile, decode, compress,
│   │           pmp, csr, core, assertions
│   └── soc/    bram, uart, clint, plic, keccak, prng, clic, gpio, pwm, wdt, spi, soc top
├── tb/         tb_five_sipp_es.sv — self-checking smoke tb (binds assertions)
├── fpga/       arty_a7/ — SoC wrapper + constraints; arty_bench/ — benchmark SoC
├── programs/   build_*.py — generators of the 16 SoC test programs
├── sw/         directed assembly tests
├── rtos/       FreeRTOS kernel, BSP and demo
├── verif/      certification tests, random lockstep, comparison with Spike
├── Makefile, build.sh, run_directed.sh, run_rtos.sh, run_tests.sh
```

## Build & run

Requires Verilator 5 and Python 3.10; the directed tests and FreeRTOS also need a RISC-V GCC.

```bash
make sim            # 16-program SoC gate
./run_directed.sh   # directed tests
./run_rtos.sh       # FreeRTOS demo
```

## What the smoke test verifies

1. Integer arithmetic (ADDI, ADD, SUB)
2. M-extension multiply (MUL)
3. Conditional branch (BNE)
4. Data memory (SW + LW round-trip against DRAM at 0x80000000)
5. CSR access (CSRRW + CSRRS on mscratch)
6. ECALL trap → handler at mtvec → MRET return
7. **DOT8** custom instruction: `[1,2,3,4]·[5,6,7,8] = 70`
8. **PRNG** (LFSR) read produces non-equal consecutive values
9. **Keccak-f[1600]** permutation of the all-zero state: the low word of lane 0 is
   `0x40E1DDE7`, the published test vector (`keccak_full.S` checks all lanes)
10. Final tohost handshake writing success code 1 to 0x20000000

## Memory map

| Range                         | Device                                 |
|-------------------------------|----------------------------------------|
| 0x00000000 – 0x0000FFFF       | IRAM (64 KB)                           |
| 0x02000000 – 0x0200FFFF       | CLINT                                  |
| 0x0C000000 – 0x0CFFFFFF       | PLIC (ids: 1 UART TX, 2 UART RX, 3-5 software, 6 PWM, 7 WDT) |
| 0x03000000 – 0x03000BFF       | CLIC-style controller (ip, ie, level)  |
| 0x10000000                    | UART (data/status, rx, 16-bit baud_div) |
| 0x11000000 / 0x12000000       | GPIO / PWM timer                       |
| 0x13000000 / 0x14000000       | Watchdog / SPI master                  |
| 0x20000000                    | tohost: test result (testbench; LEDs of the `arty_a7` wrapper) |
| 0x20001000                    | LED register (`leds` output of the SoC) |
| 0x20002000                    | Software interrupt inject: bits 0-2 raise PLIC sources 3-5 |
| 0x30000000 – 0x30000FFF       | Keccak-f[1600]                         |
| 0x30001000 – 0x3000100F       | PRNG (deterministic LFSR)              |
| 0x80000000 – 0x8000FFFF       | DRAM (64 KB)                           |

## FPGA bring-up

`fpga/arty_a7/` holds the SoC wrapper for the Arty A7-100T (50 MHz from an MMCM) and
`five_sipp_es_arty_a7.tcl`. LEDs: 0 heartbeat, 1 done, 2 pass, 3 fail. The UART is on the
USB-UART of the board; GPIO, SPI and PWM are ports of `five_sipp_es_soc`.

`fpga/arty_bench/` is the benchmark SoC: the core with block RAM, a UART transmitter and a cycle
counter. It has been built with the current core (RTL commit
`23da341`) and run on the board at 100 MHz.

## Notes for software

- Misaligned loads and stores raise an address-misaligned exception.
- Loads and stores take two extra cycles while the PMP can restrict them (S/U-mode,
  `MPRV`, or any locked entry).
- `satp` is read-only zero.
- The CLIC-style controller has its own register map (see the memory map). On its interrupts
  `mcause` holds the interrupt bit, the upper four bits of the level in bits 7:4 and the id in
  bits 3:0.
- `cycle` and `instret` are readable below M-mode when `mcounteren`/`scounteren` allow it;
  a read of `time` raises an illegal-instruction exception, so firmware can emulate it.
