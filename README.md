<div align="center">

# 5-SIPP-ES

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-2ea44f" alt="ISA"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-3.66-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-1.72-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-95%20MHz-0969da" alt="Artix-7 clock"/>
  <img src="https://img.shields.io/badge/riscv--arch--test-305%2F305-2ea44f" alt="riscv-arch-test"/>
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

- **Complete `Zcb`:** `c.lbu`, `c.lh`, `c.lhu`, `c.sb`, `c.sh`, `c.mul`, `c.zext.*`, `c.sext.*`, `c.not`
- **Vectored, preemptive interrupts:** the CLIC-style controller enters handlers through `mtvt` by level, gated by `mstatus.MIE` in M-mode; the PLIC is minimal
- **Keccak-f[1600]** is the core of SHA-3 and SHAKE. The pseudo-random block next to it has a fixed seed: never use it for keys
- **Peripheral details:** full-duplex UART, SPI mode 0, 8-bit GPIO, watchdog with interrupt or SoC reset
- **Plain SystemVerilog** without proprietary IP

---

## Performance

Measured on a Digilent Arty A7-100T, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining.

| Benchmark | Per MHz | at 100 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **3.659 CoreMark/MHz** | 365.9 CoreMark |
| Dhrystone 2.1 | **1.725 DMIPS/MHz** | 172.5 DMIPS |

Board logs, benchmark sources and build scripts: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Core only, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | |
| :--- | :---: |
| Clock (timing met) | 100 MHz |
| LUTs | 6,141 |
| Registers | 2,133 |
| DSP blocks | 4 |
| Block RAM | 0 |

---

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference) | **305 / 305** |
| Random-instruction lockstep against a reference model | 3 million instructions, 296,921 traps, 113,912 interrupts, 0 mismatches |
| Random programs compared with Spike | 2.9 million instructions, no difference beyond those the specification allows |
| Every 16-bit and 32-bit instruction code: legal or illegal | 0 wrong |
| Bounded formal verification (`riscv-formal`) | **95 / 95** checks |
| Upstream `riscv-tests` | 100 / 103 |
| SoC and directed programs | 44 / 44 |
| FreeRTOS demo | pass |
| Hardware | CoreMark and Dhrystone validated on the Arty A7-100T |

Versions, compiler flags, configurations and logs behind each result: [tests.md](tests.md).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.0 or later | Cycle-accurate RTL simulation |
| **Python** | 3.10 or later | Program generators and test image assembly |
| **RISC-V GCC** | `riscv64-unknown-elf-*` or `riscv-none-elf-*` | Bare-metal firmware (RTOS) compilation |
| **Yosys / Vivado** | 2023.2+ *(optional)* | FPGA builds |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh                 # SoC self-checking gate (16 programs)
./build.sh clean           # remove build artifacts
./run_directed.sh          # directed privilege, PMP, trap, CLIC and peripheral tests
./run_rtos.sh              # FreeRTOS demo and its no-tick control
verif/lockstep/run.sh 1 20 # random lockstep: first seed, number of seeds
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the regression baseline
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

Every script exits non-zero unless the test prints its `PASS` verdict.

---

## Repository Layout

```
5-SIPP-ES/
├── rtl/
│   ├── core/                   processor pipeline, ALU, CSR, PMP, decoder, expander
│   └── soc/                    SoC top, BRAM, CLINT, PLIC, CLIC, UART, SPI, GPIO, PWM, WDT, Keccak, PRNG (LFSR)
├── tb/                         self-checking SystemVerilog testbenches
├── fpga/                       Arty A7-100T wrapper; arty_bench/ = benchmark SoC and scripts
├── programs/                   self-checking SoC test programs (Python generators)
├── sw/directed/                self-checking assembly tests
├── rtos/                       FreeRTOS port, BSP and demo application
├── verif/lockstep/             random programs against an instruction-set model
├── verif/spike/                random programs against Spike
└── tests/                      expected golden regression baseline
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
