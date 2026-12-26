<div align="center">

# 5-SIPP-ES

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-green" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Zicsr%20%2B%20Zbb%20%2B%20Zcb%20%2B%20CLIC-blue" alt="Extensions"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact **RV32IMAC** 5-stage in-order microcontroller SoC written in SystemVerilog. It pairs a 5-stage pipeline with Supervisor/User mode support, hardware-vectored interrupts (CLIC + PLIC + CLINT), bit-manipulation and compressed extensions (`Zbb`, `Zcb`), post-quantum cryptographic acceleration (Keccak-f[1600] and TRNG), and an embedded peripheral suite.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zbb_Zcb` |
| **Microarchitecture** | 5-stage in-order pipeline (`IF` → `ID` → `EX` → `MEM` → `WB`) |
| **Branch Prediction** | 256 x 2-bit counters + 8-entry return address stack |
| **Privilege Modes** | Machine (M), Supervisor (S), User (U) |
| **Interrupt Architecture** | Core-Local Interrupt Controller (CLIC) + PLIC + CLINT |
| **Security & Cryptography** | Keccak-f[1600] accelerator, TRNG entropy block, 8-entry PMP |
| **Peripherals** | UART, SPI Master, GPIO (atomic SET/CLR/TGL), PWM/Timer, Watchdog (WDT) |
| **Bus Interfaces** | Integrated SoC interconnect with memory-mapped peripheral bus |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **5-Stage Pipelined Execution:** Single-issue `IF → ID → EX → MEM → WB` pipeline with full operand forwarding, hardware multiply/divide (`M`), atomics (`A`), and load-use hazard detection
- **Advanced Code Compression (`C` & `Zcb`) & Bitmanip (`Zbb`):** Halfword-granular fetch with straddle handling, full `Zcb` expansion (`c.lbu`, `c.lh`, `c.lhu`, `c.sb`, `c.sh`, `c.mul`, `c.zext.*`, `c.sext.*`, `c.not`), and full combinational `Zbb` ALU support
- **Dual Interrupt Controllers:** Hardware-vectored, level-preemptive **CLIC** (`mtvt`) alongside standard **CLINT** (`mtime`/`mtimecmp`/`msip`) and **PLIC**
- **Hardware Cryptography & PQC:** Memory-mapped Keccak-f[1600] permutation engine and hardware TRNG entropy harvester
- **Microcontroller Peripherals:** Full-duplex UART, SPI Master (Mode 0), 8-bit GPIO, PWM/Timer, and Watchdog Timer (WDT)
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, tested on Digilent Arty A7-100T and verified across Verilator and Vivado

---

## Resource Utilization

> These figures were measured before the pipeline speed-up changes and have not been re-measured.

Synthesized and implemented using **AMD Vivado 2023.2** targeting the **Arty A7-100T** (`xc7a100tcsg324-1`) evaluation board.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **Default** (`RV32IMAC_Zicsr_Zbb_Zcb`) | 12,580 | 0 | 12 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T** at 40 MHz, using a block-RAM benchmark SoC that is not part of this repository.

| Benchmark | Score | At 40 MHz | Previous core (simulation, same flags) |
| :--- | :---: | :---: | :---: |
| **CoreMark 1.0** | **3.755 CoreMark/MHz** | 150.2 CoreMark | 3.324 |
| **Dhrystone 2.1** (no inlining) | **1.683 DMIPS/MHz** | 67.3 DMIPS | 1.426 |

Compiler flags are listed in tests.md. These scores are not comparable with figures from other flags or memory setups.

Detailed results: **[tests.md](tests.md)**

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
make test         # full regression battery checked against tests/expected.txt
make clean        # remove build and simulation artifacts
make help         # list all targets
```

### All shell actions

```bash
./build.sh                 # SoC self-checking gate (16 programs)
./build.sh clean           # remove build artifacts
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
│   └── soc/                    SoC top, BRAM, CLINT, PLIC, CLIC, UART, SPI, GPIO, PWM, WDT, Keccak, TRNG
├── tb/                         self-checking SystemVerilog testbenches
├── fpga/                       FPGA build scripts and constraints (Arty A7-100T)
├── programs/                   self-checking SoC test programs (Python generators)
├── rtos/                       FreeRTOS port, BSP and demo application
└── tests/                      expected golden regression baseline
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
