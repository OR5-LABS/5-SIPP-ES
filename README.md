<div align="center">

# 5-SIPP-ES

**32-bit Microcontroller SoC with RV32IMAC Core, Advanced Interrupts, and Hardware Security**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Extensions-Zbb_Zcb_CLIC-blue" alt="Extensions"/>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow" alt="License: MIT"/></a>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5?logo=linkedin&logoColor=white" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-purple?logo=google-chrome&logoColor=white" alt="Visit or5.org"/></a>
</p>

</div>

---

**5-SIPP-ES** is a feature-rich, high-performance 32-bit RISC-V microcontroller SoC written in SystemVerilog. It pairs a 5-stage in-order pipeline with full supervisor mode support, hardware-vectored low-latency interrupts (CLIC + PLIC + CLINT), comprehensive bit manipulation (Zbb, Zcb), post-quantum cryptographic acceleration (Keccak-f[1600] and TRNG), and a complete suite of embedded microcontroller peripherals.

<!-- Architectural diagram on hold per project roadmap -->

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zbb_Zcb` |
| **Microarchitecture** | 5-stage in-order pipeline (`IF` → `ID` → `EX` → `MEM` → `WB`) |
| **Privilege Modes** | Machine (M), Supervisor (S), User (U) |
| **Compressed Extension** | Full C + Zcb code size reduction with halfword straddle handling |
| **Interrupt Architecture** | Core-Local Interrupt Controller (CLIC, vectored/preemptive) + PLIC + CLINT |
| **Security & Cryptography** | Keccak-f[1600] accelerator (PQC/SHA-3), TRNG entropy block, 8-entry PMP |
| **Peripherals** | UART, SPI Master, GPIO (with atomic SET/CLR/TGL), PWM/Timer, Watchdog (WDT) |
| **Bus Interfaces** | Integrated SoC interconnect with memory-mapped peripheral bus |
| **Arch Compliance** | 100% PASS on official `riscv-tests` (99/99 standard, 99/99 compressed) + `riscv-arch-test` Zcb (11/11) |
| **Target FPGA** | Artix-7 100T (`xc7a100tcsg324-1` on Digilent Arty A7) |

---

## Features

- **5-Stage Pipelined RV32 Core**: In-order single-issue pipeline featuring full operand forwarding, hardware multiply/divide (M), atomic memory operations (A), and load-use hazard detection.
- **Advanced Code Compression (C & Zcb)**: Instruction fetch stage handles halfword alignment and instruction straddling seamlessly without pipeline bubbles in straight-line execution. Expands all eleven Zcb instructions (`c.lbu`, `c.lh`, `c.lhu`, `c.sb`, `c.sh`, `c.zext.b`, `c.sext.b`, `c.zext.h`, `c.sext.h`, `c.not`, `c.mul`) directly into base 32-bit instructions.
- **Bit Manipulation (Zbb)**: Full combinational execution of `andn`, `orn`, `xnor`, `clz`, `ctz`, `cpop`, `max`, `maxu`, `min`, `minu`, `sext.b`, `sext.h`, `zext.h`, `rol`, `ror`, `rori`, `orc.b`, and `rev8` in the ALU.
- **Dual Interrupt Controller Architecture**:
  - **CLIC (Core-Local Interrupt Controller)**: Hardware-vectored dispatch via `mtvt` table and level-based preemption (low-level ISR preempted by higher-level ISR with clean unwind).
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

Synthesized and implemented with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`).

| Component / Target | Slice LUTs | Logic LUTs | Memory LUTs | Registers (FF) | DSP48E1 | Block RAM | LUT Utilization |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **5-SIPP-ES Core (OOC)** | **12,580** | 12,532 | 48 | **1,850** | **12** | **0** | **19.8%** |
## Benchmark Metrics

Measured in cycle-accurate Verilator simulation and bare-metal execution on physical FPGA silicon targeting the **Digilent Arty A7-100T** (`xc7a100tcsg324-1`).

| Benchmark | Simulation (Verilator) | FPGA (Arty A7-100T @ 50 MHz) |
| :--- | :--- | :--- |
| **CoreMark 1.0** (1,000 iterations) | **2.34 CoreMark/MHz** (428,754 cycles/iter, CRC Validated) | **2.02 CoreMark/MHz** (101.0 CoreMark) |
| **CoreMark 1.0** (10 iterations) | **2.02 CoreMark/MHz** (493,788 cycles/iter, CRC Validated) | **2.02 CoreMark/MHz** (101.0 CoreMark) |
| **Dhrystone 2.1** (1,000 runs) | **0.95 DMIPS/MHz** (636 cycles/run, 78,591 Dhrystones/sec @ 50 MHz) | **0.95 DMIPS/MHz** (44.73 DMIPS) |

```bash
# Run CoreMark simulation
cd coremark && ./run_coremark_10.sh

# Run Dhrystone simulation
cd dhrystone && ./run_dhrystone.sh

# Build & run benchmarks on physical Arty A7-100T FPGA
cd coremark && ./run_coremark_arty.sh
cd dhrystone && ./run_dhrystone_arty.sh
```

Detailed results, compiler flags, and methodology: **[benchmarks.md](benchmarks.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.0 or later | Primary cycle-accurate simulation and verification engine |
| **Python** | 3.10 or later | Program generators and test image assembly |
| **RISC-V GCC** | `riscv64-unknown-elf-*` or `riscv-none-elf-*` | Bare-metal benchmark and compliance compilation |
| **Yosys / Vivado** | 2023.2+ *(optional)* | Synthesis and FPGA implementation for Arty A7 |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A top-level **Makefile** covers all common workflows:

### Makefile targets

```bash
make              # compile Verilator simulator + run 17-test SoC gate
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
./build.sh                 # SoC self-checking gate (17 programs)
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the regression baseline
./run_isa.sh [suite ...]   # official riscv-tests (rv32ui, rv32um, rv32ua, rv32uc, rv32uzbb, rv32mi, rv32si)
./run_isa_rvc.sh           # the same 99 tests assembled with compressed instructions (-march=rv32imac_..._zcb)
./run_rvc_directed.sh      # edge-case tests: straddled instructions, compressed branches, compressed traps
./run_arch_test.sh         # official riscv-arch-test Zcb compliance suite (11 tests)
```

Every test script verifies expected `tohost` values (where `1` = PASS and `2` = gated FAIL sentinel for deliberate negative controls). Any missing handshake or assertion trips exit code 1.

### What each test covers

| Test | Program | What it checks | Result |
| :--- | :--- | :--- | :---: |
| `smoke` | `build_smoke.py` | Core pipeline, ALU, branch, memory, Keccak accelerator, TRNG | **PASS** |
| `timer-IRQ/WFI` | `build_irq.py pos` | CLINT timer interrupt delivery & WFI unblocking | **PASS** |
| `timer-IRQ neg-gate` | `build_irq.py neg` | Negative control: timer interrupt disabled must not trap | **PASS (gated)** |
| `PLIC ext-IRQ` | `build_plic.py pos` | PLIC external interrupt assertion, claim, and completion | **PASS** |
| `PLIC neg-gate` | `build_plic.py neg` | Negative control: PLIC disabled source must not trap | **PASS (gated)** |
| `CLIC vec+preempt` | `build_clic.py pos` | Hardware-vectored dispatch via `mtvt` + preemption | **PASS** |
| `CLIC neg level-gate`| `build_clic.py nopre` | Lower-level ISR must not preempt higher-level handler | **PASS (gated)** |
| `CLIC neg en-gate` | `build_clic.py noen` | Unset `clicintie` prevents dispatch | **PASS (gated)** |
| `GPIO out/in/set/clr`| `build_gpio.py pos` | Loopback out-to-in, atomic SET/CLR/TGL operations | **PASS** |
| `GPIO neg dir-gate` | `build_gpio.py neg` | Negative control: DIR=0 prevents output driving | **PASS (gated)** |
| `PWM timer periodic`| `build_pwm.py pos` | Prescaler + period match & interrupt generation | **PASS** |
| `PWM neg en-gate` | `build_pwm.py neg` | Negative control: enable=0 keeps counter idle | **PASS (gated)** |
| `WDT kick/timeout` | `build_wdt.py pos` | Watchdog serviced in time stays quiet | **PASS** |
| `WDT neg fires` | `build_wdt.py neg` | Unserviced watchdog triggers reset/trap | **PASS (gated)** |
| `SPI loopback byte` | `build_spi.py pos` | SPI master MOSI-to-MISO loopback byte exchange | **PASS** |
| `SPI neg en-gate` | `build_spi.py neg` | Negative control: disabled SPI initiates no transfer | **PASS (gated)** |

Full pass/fail results and test matrices are documented in **[tests.md](tests.md)**.

---

## RISC-V Architectural Compliance

5-SIPP-ES is verified against both the official **Berkeley ISA suites** (`riscv-tests`) and the official **RISC-V Architecture Test suite** (`riscv-arch-test`) for Zcb extension compliance.

### 1. Official RISC-V ISA Suites (`riscv-tests`)

```bash
./run_isa.sh               # standard ISA tests
./run_isa_rvc.sh           # compressed stress tests
```

| Suite | Instructions Tested | Standard Run (`rv32ima`) | Compressed Run (`rv32imac_zcb`) |
| :--- | :--- | :---: | :---: |
| `rv32ui` | Base integer arithmetic, branches, jumps, memory | 41/41 PASS | 41/41 PASS |
| `rv32um` | Hardware multiply and divide (`mul*`, `div*`, `rem*`) | 8/8 PASS | 8/8 PASS |
| `rv32ua` | Atomic memory operations (`lr.w`, `sc.w`, `amo*.w`) | 10/10 PASS | 10/10 PASS |
| `rv32uc` | 16-bit compressed instruction encodings | 1/1 PASS | 1/1 PASS |
| `rv32uzbb` | Bitmanip Zbb (`clz`, `ctz`, `cpop`, `max`, `min`, `rev8`) | 18/18 PASS | 18/18 PASS |
| `rv32mi` | Machine-mode privilege, traps, CSRs, PMP, unaligned | 16/16 PASS | 16/16 PASS |
| `rv32si` | Supervisor-mode privilege, `sret`, `wfi`, delegation | 5/5 PASS | 5/5 PASS |
| **Total** | | **99/99 PASS** | **99/99 PASS** |

### 2. Official Architectural Compliance (`riscv-arch-test` Zcb Suite)

```bash
./run_arch_test.sh         # runs official Zcb compliance test suite
```

| Suite | Tests | Description | Result |
| :--- | :---: | :--- | :---: |
| `Zcb` | 7 | `c.lbu`, `c.lh`, `c.lhu`, `c.not`, `c.sb`, `c.sh`, `c.zext.b` | **7/7 PASS** |
| `ZcbM` | 1 | `c.mul` (16-bit compressed multiply) | **1/1 PASS** |
| `ZcbZbb` | 3 | `c.sext.b`, `c.sext.h`, `c.zext.h` (compressed sign/zero extension) | **3/3 PASS** |
| **Total** | **11** | | **11/11 PASS** |

---

## Peripheral Subsystem & Interrupt Architecture

5-SIPP-ES integrates a dual interrupt controller architecture coupled with a complete microcontroller peripheral suite:

### 1. Dual Interrupt Controllers

- **Core-Local Interrupt Controller (CLIC)**:
  - Hardware-vectored interrupt dispatch through the memory-mapped vector table pointer (`mtvt`).
  - Level-based preemption: a higher-priority interrupt can preempt an ongoing lower-level ISR, automatically pushing return context and performing clean unwind upon completion.
  - Per-interrupt configuration registers (`clicintattr`, `clicintie`, `clicintip`, `clicintctl`) for level and priority configuration.
- **Platform-Level Interrupt Controller (PLIC) & CLINT**:
  - Standard RISC-V PLIC managing external peripheral interrupt routing with priority thresholds, claim, and completion.
  - Standard Core-Local Interruptor (CLINT) providing `mtime`, `mtimecmp`, and software interrupt (`msip`) registers.

### 2. Memory-Mapped Peripheral Suite

| Peripheral | Features | Register Capabilities |
| :--- | :--- | :--- |
| **UART** | Full-duplex 8N1 serial communication | Programmable baud rate divider, TX FIFO, RX FIFO status, overrun detect |
| **SPI Master** | High-speed synchronous serial interface (Mode 0) | Programmable SCK frequency divider, 8-bit bidirectional transfer |
| **GPIO** | 8-bit general-purpose digital I/O | Direction control, input read with loopback, atomic `SET`, `CLR`, and `TGL` registers |
| **PWM / Timer** | 16-bit periodic timer and pulse-width modulator | Configurable prescaler, period register, compare register, periodic interrupt |
| **Watchdog (WDT)** | Hardware safety timeout counter | Service key register (`WDT_FEED`), configurable timeout threshold, reset trigger |
| **Keccak-f[1600]** | SHA-3 / SHAKE / ML-KEM accelerator | 1600-bit internal state, byte-accessible buffer, autonomous permutation rounds |
| **TRNG** | True random number generator | Entropy harvester, ring oscillator sampling, randomness health monitor |

---

## Repository Layout

```
5-SIPP-ES/
├── Makefile                    top-level Makefile for Verilator build and test
├── README.md                   system overview and quick-start guide
├── benchmarks.md               detailed CoreMark and Dhrystone benchmark report
├── tests.md                    full verification matrix and test audit
├── build.sh                    Verilator SoC compilation and gate regression
├── run_tests.sh                CI regression driver against tests/expected.txt
├── run_isa.sh                  official riscv-tests ISA test runner
├── run_isa_rvc.sh              RVC compressed instruction stress test runner
├── run_rvc_directed.sh         directed edge-case RVC test runner
├── run_arch_test.sh            official riscv-arch-test Zcb compliance runner
├── coremark/                   bare-metal CoreMark 1.0 benchmark suite
├── dhrystone/                  bare-metal Dhrystone 2.1 benchmark suite
├── rtl/
│   ├── core/                   processor pipeline, ALU, CSR, PMP, decoder, expander
│   └── soc/                    SoC top, BRAM, CLINT, PLIC, CLIC, UART, SPI, GPIO, PWM, WDT, Keccak, TRNG
├── programs/                   self-checking SoC test programs (Python generators)
├── tb/                         self-checking SystemVerilog testbenches
├── fpga/                       FPGA build scripts and constraints (Arty A7-100T)
├── tests/
│   ├── arch/five_sipp_es/      architecture compliance DUT macros and linker scripts
│   ├── expected.txt            regression baseline for exit codes and verdict counts
│   └── isa/rvc_directed/       directed RVC edge-case test programs
└── third_party/
    ├── riscv-tests/            vendored official RISC-V ISA tests
    └── riscv-arch-test/        vendored official RISC-V architectural compliance tests
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
