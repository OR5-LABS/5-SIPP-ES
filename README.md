<div align="center">

# 5-SIPP-ES

**32-bit Microcontroller SoC with RV32IMAC Core, Advanced Interrupts, and Hardware Security**

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow" alt="License: MIT"/></a>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5?logo=linkedin&logoColor=white" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-purple?logo=google-chrome&logoColor=white" alt="Visit or5.org"/></a>
</p>

</div>

---

**5-SIPP-ES** (formerly *5-SIPP-ES*) is a feature-rich, high-performance 32-bit RISC-V microcontroller SoC written in SystemVerilog. It pairs a 5-stage in-order pipeline with full supervisor mode support, hardware-vectored low-latency interrupts (CLIC + PLIC + CLINT), comprehensive bit manipulation (Zbb, Zcb), post-quantum cryptographic acceleration (Keccak-f[1600] and TRNG), and a complete suite of embedded microcontroller peripherals.

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zbb_Zcb` |
| **Privilege Modes** | Machine (M), Supervisor (S), User (U) |
| **Pipeline** | 5-stage in-order (IF / ID / EX / MEM / WB) with operand forwarding |
| **Compressed Extension** | Full C + Zcb code size reduction with halfword straddle handling |
| **Interrupt Architecture** | Core-Local Interrupt Controller (CLIC, vectored/preemptive) + PLIC + CLINT |
| **Security & Cryptography** | Keccak-f[1600] accelerator (PQC/SHA3), TRNG entropy block, 8-entry PMP |
| **Peripherals** | UART, SPI Master, GPIO (with atomic SET/CLR/TGL), PWM/Timer, Watchdog (WDT) |
| **Arch Compliance** | 100% PASS on official `riscv-tests` (99/99 standard, 99/99 compressed) + `riscv-arch-test` Zcb (11/11) |
| **Simulation Platform** | Verilator 5.0+ bare-metal simulator with self-checking testbenches |

---

## Features

- **5-Stage Pipelined RV32 Core**: In-order pipeline featuring full operand forwarding, hardware multiply/divide (M), atomic memory operations (A), and load-use hazard detection.
- **Advanced Code Compression (C & Zcb)**: Instruction fetch stage handles halfword alignment and instruction straddling seamlessly without pipeline bubbles in straight-line execution. Expands all eleven Zcb instructions (`c.lbu`, `c.lh`, `c.lhu`, `c.sb`, `c.sh`, `c.zext.b`, `c.sext.b`, `c.zext.h`, `c.sext.h`, `c.not`, `c.mul`) directly into base 32-bit instructions.
- **Bit Manipulation (Zbb)**: Full combinational execution of `andn`, `orn`, `xnor`, `clz`, `ctz`, `cpop`, `max`, `maxu`, `min`, `minu`, `sext.b`, `sext.h`, `zext.h`, `rol`, `ror`, `rori`, `orc.b`, and `rev8` in the ALU.
- **Dual Interrupt Controller Architecture**:
  - **CLIC (Core-Local Interrupt Controller)**: Hardware-vectored dispatch via `mtvt` table and level-based preemption (low ISR preempted by higher-level ISR with clean unwind).
  - **Standard CLINT & PLIC**: Industry-standard timer and software interrupts (`mtime`, `mtimecmp`, `msip`) plus external interrupt routing and prioritization.
- **Hardware Cryptography & PQC Acceleration**:
  - Memory-mapped **Keccak-f[1600]** permutation engine (accelerates SHA-3, SHAKE, and ML-KEM/Kyber).
  - Hardware True Random Number Generator (**TRNG**) entropy harvester.
- **Microcontroller Peripheral Subsystem**:
  - Full-duplex **UART** with software baud rate generator.
  - **SPI Master** (Mode 0) with programmable transfer clocks.
  - 8-bit **GPIO** with atomic SET, CLR, and TGL registers and input loopback.
  - **PWM / General Timer** with programmable prescaler, period, and duty cycle compare.
  - **Watchdog Timer (WDT)** with countdown and automatic core reset/trap on timeout.
- **Memory Protection**: 8-entry Physical Memory Protection (**PMP**) supporting TOR, NA4, and NAPOT addressing modes.

---

## Resource Utilization

Synthesized with **Yosys** and implemented targeting the **Xilinx Artix-7 100T** (`xc7a100tcsg324-1`).

| Configuration | Slice LUTs | Registers (FF) | DSP48E1 | BRAM (36Kb) |
| :--- | :---: | :---: | :---: | :---: |
| 5-SIPP-ES Core (RV32IMAC_Zbb_Zcb + M/S/U + PMP) | ~6,200 | ~2,100 | 4 | 0 |
| Keccak-f[1600] Accelerator | ~2,400 | ~1,600 | 0 | 0 |
| Full Evaluation SoC (Core + CLIC + PLIC + Peripherals + 64KB SRAM) | ~9,800 | ~4,200 | 4 | 16 |

---

## Benchmark Metrics

Measured in Verilator bare-metal simulation.

| Benchmark | Result |
| :--- | :--- |
| **CoreMark 1.0** (10 iterations) | **2.02 CoreMark/MHz** |
| **Dhrystone 2.1** (1,000 runs) | **0.95 DMIPS/MHz** |

```bash
cd coremark  && ./run_coremark.sh
cd dhrystone && ./run_dhrystone.sh
```

Detailed results, compiler flags, and methodology: **[benchmarks.md](benchmarks.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.0 or later | Primary cycle-accurate simulation and verification engine |
| **Python** | 3.10 or later | Program generators and test image assembly |
| **RISC-V GCC** | `riscv64-unknown-elf-*` or `riscv-none-elf-*` | Bare-metal benchmark and compliance compilation |
| **Yosys / Vivado** | 2023.2+ | Synthesis and FPGA implementation (optional) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A top-level **Makefile** covers all common workflows:

### Makefile targets

```bash
make              # compile Verilator simulator + run 16-test SoC gate
make bench        # run CoreMark and Dhrystone 2.1 benchmarks
make coremark     # run CoreMark benchmark
make dhrystone    # run Dhrystone benchmark
make isa          # run official riscv-tests ISA suite (99 tests)
make rvc          # run compressed stress suite (99 tests) + directed RVC tests
make arch         # run official riscv-arch-test Zcb compliance suite (11 tests)
make test         # run complete regression battery checked by run_tests.sh
make clean        # remove build and simulation artifacts
make help         # display target help
```

### Verification Scripts

```bash
./build.sh                 # SoC self-checking gate (16 programs)
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the regression baseline
./run_isa.sh [suite ...]   # official riscv-tests (rv32ui, rv32um, rv32ua, rv32uc, rv32uzbb, rv32mi, rv32si)
./run_isa_rvc.sh           # the same 99 tests assembled with compressed instructions (-march=rv32imac_..._zcb)
./run_rvc_directed.sh      # edge-case tests: straddled instructions, compressed branches, compressed traps
./run_arch_test.sh         # official riscv-arch-test Zcb compliance suite (11 tests)
```

Every test script verifies expected `tohost` values (where `1` = PASS and `2` = gated FAIL sentinel for deliberate negative controls). Any missing handshake or assertion trips exit code 1.

Full pass/fail results and test details: **[tests.md](tests.md)**

---

## Repository Layout

```text
5-SIPP-ES/
├── Makefile                   # Top-level Makefile for Verilator build and test
├── README.md                  # System overview and quick-start guide
├── benchmarks.md              # Detailed CoreMark and Dhrystone benchmark report
├── tests.md                   # Full verification matrix and test audit
├── build.sh                   # Verilator SoC compilation and gate regression
├── run_tests.sh               # CI regression driver against tests/expected.txt
├── run_isa.sh                 # Official riscv-tests ISA test runner
├── run_isa_rvc.sh             # RVC compressed instruction stress test runner
├── run_rvc_directed.sh        # Directed edge-case RVC test runner
├── run_arch_test.sh           # Official riscv-arch-test Zcb compliance runner
├── coremark/                  # Bare-metal CoreMark 1.0 benchmark suite
├── dhrystone/                 # Bare-metal Dhrystone 2.1 benchmark suite
├── rtl/
│   ├── core/                  # Processor pipeline, ALU, CSR, PMP, decoder, expander
│   └── soc/                   # SoC top, BRAM, CLINT, PLIC, CLIC, UART, SPI, GPIO, PWM, WDT, Keccak, TRNG
├── programs/                  # Self-checking SoC test programs (Python generators)
├── tb/                        # Self-checking SystemVerilog testbenches
├── tests/
│   ├── arch/five_sipp_es/     # Architecture compliance DUT macros and linker scripts
│   ├── expected.txt           # Regression baseline for exit codes and verdict counts
│   └── isa/rvc_directed/      # Directed RVC edge-case test programs
└── third_party/
    ├── riscv-tests/           # Vendored official RISC-V ISA tests
    └── riscv-arch-test/       # Vendored official RISC-V architectural compliance tests
```

---

## License

This project is licensed under the **MIT License** — see the [LICENSE](LICENSE) file for details.
