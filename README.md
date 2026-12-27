<div align="center">

# 5-SIPP-ES

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-2ea44f" alt="ISA"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-3.66-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-1.72-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-95%20MHz-0969da" alt="Artix-7 clock"/>
  <img src="https://img.shields.io/badge/Certification-305%2F305-2ea44f" alt="Certification"/>
  <img src="https://img.shields.io/badge/License-MIT-lightgrey" alt="License"/>
</p>

<p align="center">
  <a href="#performance">Performance</a> ·
  <a href="#verification">Verification</a> ·
  <a href="#build--test">Build &amp; Test</a> ·
  <a href="tests.md">Test report</a> ·
  <a href="https://or5.org">or5.org</a> ·
  <a href="https://www.linkedin.com/company/open-risc-v/">LinkedIn</a>
</p>

</div>

**A complete 5-stage microcontroller SoC.** 5-SIPP-ES pairs an RV32IMAC core with machine, supervisor and user modes, an 8-entry PMP, vectored preemptive interrupts, a Keccak accelerator and a full set of peripherals.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei_Zbb_Zcb` + custom `DOT8` |
| **Microarchitecture** | 5-stage in-order pipeline (`IF` → `ID` → `EX` → `MEM` → `WB`) |
| **Branch Prediction** | 512 x 2-bit counters indexed with 4 bits of branch history, 128-entry branch target buffer, 8-entry return address stack |
| **Privilege Modes** | Machine (M), Supervisor (S), User (U) |
| **Interrupt Architecture** | CLIC-style controller (own register map, not the ratified CLIC memory map) + PLIC + CLINT |
| **Memory Protection** | 8-entry PMP on instruction fetch, loads, stores and atomics; `mstatus.MPRV` |
| **Cryptography** | Keccak-f[1600] accelerator (24 cycles per permutation). **No entropy source**: the SoC contains a deterministic LFSR for reproducible simulation only |
| **Peripherals** | UART, SPI Master, GPIO (atomic SET/CLR/TGL), PWM/Timer, Watchdog (WDT) |
| **Bus Interfaces** | Synchronous-read instruction and data ports (address one clock before data); memory-mapped peripherals. No AXI/AHB bridge |
| **Debug** | None (no JTAG or Debug Module); the core has a retirement trace port |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **5-Stage Pipelined Execution:** Single-issue `IF → ID → EX → MEM → WB` pipeline with full operand forwarding, hardware multiply/divide (`M`), atomics (`A`), and load-use hazard detection
- **Advanced Code Compression (`C` & `Zcb`) & Bitmanip (`Zbb`):** Halfword-granular fetch with straddle handling, full `Zcb` expansion (`c.lbu`, `c.lh`, `c.lhu`, `c.sb`, `c.sh`, `c.mul`, `c.zext.*`, `c.sext.*`, `c.not`), and `Zbb`
- **Dual Interrupt Controllers:** Hardware-vectored, level-preemptive CLIC-style controller (`mtvt`, gated by `mstatus.MIE` in M-mode) alongside **CLINT** (`mtime`/`mtimecmp`/`msip`) and a minimal **PLIC**
- **Keccak accelerator:** Memory-mapped Keccak-f[1600] permutation engine, the core of SHA-3 and SHAKE. The pseudo-random block next to it is a fixed-seed LFSR: never use it for keys
- **Microcontroller Peripherals:** Full-duplex UART, SPI Master (Mode 0), 8-bit GPIO, PWM/Timer, and Watchdog Timer (WDT, interrupt or SoC reset)
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, simulated with Verilator and run on the Digilent Arty A7-100T

---

## Performance

Measured on a Digilent Arty A7-100T, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining.

| Benchmark | Per MHz | at 95 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **3.659 CoreMark/MHz** | 347.6 CoreMark |
| Dhrystone 2.1 | **1.725 DMIPS/MHz** | 163.8 DMIPS |

Board logs: [fpga/arty_bench/results/](fpga/arty_bench/results/). Compiler flags: [tests.md](tests.md). To reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Core only, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | |
| :--- | :---: |
| Clock (timing met) | 95 MHz |
| LUTs | 5,948 |
| Registers | 2,102 |
| DSP blocks | 4 |
| Block RAM | 0 |

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V certification tests (`riscv-arch-test`, Sail reference) | **305 / 305** |
| Random-instruction lockstep against a reference model | 2 million instructions, 205,730 traps, 76,785 interrupts, 0 mismatches |
| Bounded formal verification (`riscv-formal`) | **95 / 95** checks |
| Upstream `riscv-tests` | 100 / 103 |
| SoC and directed programs | 42 / 42 |
| FreeRTOS demo | pass |
| Hardware | CoreMark and Dhrystone validated on the Arty A7-100T |

The full test report, with the versions, configurations and logs behind each result, is in [tests.md](tests.md).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.0 or later | Cycle-accurate RTL simulation |
| **Python** | 3.10 or later | Program generators and test image assembly |
| **RISC-V GCC** | `riscv64-unknown-elf-*` or `riscv-none-elf-*` | Bare-metal firmware (RTOS) compilation |
| **Yosys / Vivado** | 2023.2+ *(optional)* | Synthesis and FPGA implementation for Digilent Arty A7-100T (xc7a100tcsg324-1) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For fine-grained control every action is also available directly through the shell runners.

### Makefile targets

```bash
make              # compile Verilator simulator + run 16-test SoC gate
make test         # gate, directed tests and FreeRTOS, checked against tests/expected.txt
make clean        # remove build and simulation artifacts
make help         # list all targets
```

### All shell actions

```bash
./build.sh                 # SoC self-checking gate (16 programs)
./build.sh clean           # remove build artifacts
./run_directed.sh          # directed privilege, PMP, trap, CLIC and peripheral tests
./run_rtos.sh              # FreeRTOS demo and its no-tick control
verif/lockstep/run.sh 1 20 # random lockstep: first seed, number of seeds
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the regression baseline
```

Every action exits non-zero if the testbench reports `FAIL`, `TIMEOUT`, `MISMATCH`, or does not print its `PASS` verdict.

For in depth results and per-test details: **[tests.md](tests.md)**.

---

## Repository Layout

```
5-SIPP-ES/
├── Makefile                    top-level build & test entry point
├── build.sh                    Verilator SoC compilation and gate regression
├── run_tests.sh                automated regression runner (checks against tests/expected.txt)
├── tests.md                    comprehensive verification & test report
├── rtl/
│   ├── core/                   processor pipeline, ALU, CSR, PMP, decoder, expander
│   └── soc/                    SoC top, BRAM, CLINT, PLIC, CLIC, UART, SPI, GPIO, PWM, WDT, Keccak, PRNG (LFSR)
├── tb/                         self-checking SystemVerilog testbenches
├── fpga/                       Arty A7-100T wrapper; arty_bench/ = benchmark SoC and scripts
├── programs/                   self-checking SoC test programs (Python generators)
├── sw/directed/                self-checking assembly tests
├── rtos/                       FreeRTOS port, BSP and demo application
├── verif/lockstep/             random programs against an instruction-set model
└── tests/                      expected golden regression baseline
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
