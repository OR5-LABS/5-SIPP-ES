# 5-SIPP-ES — RV32IMAC SoC in SystemVerilog

A SystemVerilog RV32IMAC SoC with a Keccak accelerator and an int8 dot-product instruction.
Verified in simulation; no ASIC flow and no formal proofs.

| Layer         | 5-SIPP-ES                                                          |
|---------------|----------------------------------------------------------------|
| **ISA**       | RV32IMAC (M-ext, RVC decoder) + custom DOT8                    |
| **Privilege** | M + S + U                                                      |
| **Pipeline**  | 5-stage in-order, forwarding, load-use stall                   |
| **Traps**     | medeleg/mideleg, vectored mtvec/stvec, MRET/SRET, all resolved in EX |
| **PMP**       | 8 entries, NA4/NAPOT/TOR + L; fetch, load, store, AMO; MPRV    |
| **CLINT**     | mtime, mtimecmp, msip                                          |
| **PLIC**      | 8 sources (UART TX + RX both routed), M+S contexts             |
| **Counters**  | mcycle, minstret; mhpm3..6 all count retired instructions      |
| **UART**      | **synthesizable 8-N-1 + sim `$write` hook + runtime baud_div** |
| **PQC**       | Keccak-f[1600] permutation (no entropy source; LFSR for simulation) |
| **AI**        | `DOT8 rd, rs1, rs2` — signed int8x4 dot product (1/cycle, 1-cycle use delay) |
| **SVA**       | 9 procedural assertions (PC-no-X, x0-write, redirect, traps…)  |
| **FPGA**      | Top wrapper for Arty A7                                       |

## What landed in v2 (this turn)

- **Real UART**: replaced the `$write`-only model with a synthesizable
  8-N-1 UART that drives a real `serial_tx` pin, samples `serial_rx`,
  exposes a runtime `baud_div` register, signals TX and RX interrupts
  to the PLIC, and keeps the simulation `$write` hook for testbench
  trace continuity.
- **Parameterized SoC**: `five_sipp_es_soc` now accepts `CLK_HZ`, `UART_BAUD`,
  `IRAM_WORDS`, `DRAM_WORDS` so FPGA tops can right-size for the target
  device without forking the SoC.
- **FPGA top-level wrappers + constraints** for Digilent Arty A7-100T.
  XDC constraint file included.
- **FPGA support modules** ([`fpga/common/`](../fpga/common/)): reset synchronizer
  and behavioral PLL stub shared by the board wrappers.
- **SVA assertions**: procedural immediate assertions on PC validity,
  x0 write integrity, redirect handshake, trap delivery, memory-protocol
  mutual exclusion, byte-enable legality, privilege-bit legality, and
  pipeline liveness. Works under Icarus 12 (no full SVA needed).
- **CI** under [`.github/workflows/ci.yml`](../.github/workflows/ci.yml).

## Keccak accelerator

- [five_sipp_es_keccak.sv](../rtl/soc/five_sipp_es_keccak.sv) — Keccak-f[1600] permutation
  (1 round / cycle, 24 cycles per call), the permutation under SHA-3 and
  SHAKE, which ML-KEM and ML-DSA use. `sw/directed/keccak_full.S` checks all 25
  lanes of `Keccak-f[1600](0)`; lane 0 is `0xF1258F79_40E1DDE7`.
- [five_sipp_es_prng.sv](../rtl/soc/five_sipp_es_prng.sv) — deterministic LFSR with a fixed
  reset value, for reproducible simulation. It is **not** an entropy source and must
  not seed key generation; a product needs a real one here.

## DOT8 instruction

A new custom-encoded RISC-V instruction lives in the ISA itself:

```
DOT8 rd, rs1, rs2     funct7=0000000, funct3=000, opcode=0001011 (CUSTOM-0)
```

`rd = sum_i (sext8(rs1[i]) * sext8(rs2[i]))` for i = 0..3.  It computes a
signed int8×4 dot product, the inner step of INT8-quantized neural networks. The
products are registered at the end of EX and summed in MEM
([five_sipp_es_core.sv](../rtl/core/five_sipp_es_core.sv)); one can start every cycle and a direct
user waits one cycle. No neural-network benchmark has been run. Decoded by
[five_sipp_es_decode.sv](../rtl/core/five_sipp_es_decode.sv).

## Layout

```
five_sipp_es/
├── rtl/
│   ├── core/    five_sipp_es_pkg.sv, alu, regfile, decode, compress,
│   │           pmp, csr, core, assertions
│   └── soc/    bram, uart, clint, plic, keccak, prng, clic, gpio, pwm, wdt, spi, soc top
├── tb/         tb_five_sipp_es.sv — self-checking smoke tb (binds assertions)
├── fpga/       arty_a7/ — top wrappers + constraints
├── programs/   build_smoke.py — hand-assembled .hex program
├── Makefile, build.sh
```

## Build & run

Requires Verilator 5 and Python 3; the directed tests and FreeRTOS also need a RISC-V GCC.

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
9. **Keccak-f[1600]** permutation of all-zero state matches the NIST/Keccak
    team standard test vector (lane[0].lo == `0x40E1DDE7`)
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
| 0x20000000                    | tohost (sim only)                      |
| 0x30000000 – 0x30000FFF       | Keccak-f[1600]                         |
| 0x30001000 – 0x3000100F       | PRNG (LFSR, not an entropy source)     |
| 0x80000000 – 0x8000FFFF       | DRAM (64 KB)                           |

## FPGA bring-up

`fpga/arty_a7/` holds the SoC wrapper for the Arty A7-100T (50 MHz from an MMCM) and
`five_sipp_es_arty_a7.tcl`. LEDs: 0 heartbeat, 1 done, 2 pass, 3 fail. GPIO, SPI and PWM are SoC
ports that this wrapper does not route to board pins. `fpga/arty_bench/` is the benchmark SoC.
Neither has been built with the current core yet.

## Known limitations

- Misaligned loads and stores trap; there is no hardware support for them.
- Loads and stores take one extra cycle while the PMP can restrict them (S/U-mode,
  `MPRV`, or any locked entry).
- No MMU (`satp` is read-only zero), caches, FPU, debug module or AXI/AHB bridge.
- The CLIC-style controller has its own register map and `mcause` layout, so software
  written for the ratified CLIC specification needs changes.
- `cycle` and `instret` are readable below M-mode when `mcounteren`/`scounteren` allow it;
  `time` traps as illegal, for emulation by firmware.
- Loads from memory that was never written return whatever the memory holds; in a
  four-state simulator that is X. FPGA block RAM powers up to zero.
- No formal proofs, coverage figures or ASIC results.
