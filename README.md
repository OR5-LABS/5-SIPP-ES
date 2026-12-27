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

A compact **RV32IMAC** 5-stage in-order microcontroller SoC written in SystemVerilog. It pairs a 5-stage pipeline with Supervisor/User mode support, hardware-vectored preemptive interrupts (a CLIC-style controller) plus PLIC and CLINT, bit-manipulation and compressed extensions (`Zbb`, `Zcb`), a Keccak-f[1600] accelerator, and an embedded peripheral suite.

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

## Resource Utilization

Implemented with **AMD Vivado 2023.2** on the **Arty A7-100T** (`xc7a100tcsg324-1`, slowest speed grade) at 95 MHz, timing met (WNS +0.120 ns, WHS +0.053 ns).

| Configuration | LUTs | Registers | BRAM | DSP |
| :--- | :---: | :---: | :---: | :---: |
| **Core** (`RV32IMAC_Zbb_Zcb`, M/S/U, PMP, CLIC interface) | 5,948 | 2,102 | 0 | 4 |
| Whole benchmark design (core, 96 KB RAM, UART) | 6,006 | 2,237 | 24 | 4 |

---

## Benchmark Metrics

Measured on a Digilent Arty A7-100T at 95 MHz (RTL commit `179ab18`), code and data in on-chip block RAM, GCC 14.2.0.

| Benchmark | Per MHz | At 95 MHz | Previous RTL, at 40 MHz |
| :--- | :---: | :---: | :---: |
| **CoreMark 1.0**, `rv32im` | **3.659 CoreMark/MHz** | 347.6 CoreMark | 3.755 (150.2) |
| **Dhrystone 2.1** (500,000 runs, no inlining) | **1.725 DMIPS/MHz** | 163.8 DMIPS | 1.683 (67.3) |

CoreMark ran 4,750 iterations (13.7 s) with the unmodified EEMBC sources. Board output and timing: [fpga/arty_bench/results/](fpga/arty_bench/results/). To reproduce, see [fpga/arty_bench/](fpga/arty_bench/). Compiler flags are in tests.md; scores built with other flags or memory systems are not directly comparable.

Detailed results: **[tests.md](tests.md)**

---

## Verification

RTL commit `179ab18`. All tests are simulations, except the formal checks and the board.

| Test | Result |
| :--- | :--- |
| RISC-V certification tests | **305 of 305** |
| Random programs in lockstep with an instruction-set model | 2,000,000 instructions, 0 mismatches, with 205,730 traps and 76,785 interrupts |
| Upstream `riscv-tests` | 100 of 103 |
| SoC programs and directed tests | 16 and 26 programs, all pass |
| FreeRTOS demo | pass; stalls with the tick disabled, as it should |
| Bounded formal checks (`riscv-formal`) | 95 of 95; no counterexample within 12 to 14 cycles from reset |
| Arty A7-100T | CoreMark and Dhrystone validated at 95 MHz |

Certification tests: `riscv-arch-test` `ff048d2` with expected results from the Sail model 0.17.1; only what the core declares is selected. The lockstep model is an independent instruction-set simulator written for this project. Of the three failing `riscv-tests`, two need features this core does not have, and one asks for a trap that the specification leaves open; see [tests.md](tests.md).

Certification found two defects that are fixed in this version: `WFI` in user mode could stop the core, and `mstatus.MXR` and `TVM` were writable. Not covered: the certification suite has no tests for the CLIC-style controller and `DOT8`; the lockstep covers both. The formal checks do not check divider arithmetic, and `liveness` was not run because `WFI` may wait without limit. Details and logs: [tests.md](tests.md), [verif/results/](verif/results/).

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
