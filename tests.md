# Verification & Test Report — 5-SIPP-ES

**Core Identity:** 5-SIPP-ES — 32-bit Microcontroller SoC with RV32IMAC Core, Advanced Interrupts & CLIC  
**Target Architecture:** `RV32IMAC + Zicsr + Zbb + Zcb + CLIC`  
**Pipeline Microarchitecture:** 5-Stage In-Order Single-Issue Pipeline (IF/ID/EX/MEM/WB, branch prediction, M/S/U privilege), synchronous-read memories, CLIC-style vectored preemptive interrupts  
**Target FPGA Platform:** Digilent Arty A7-100T (`xc7a100tcsg324-1`)  
**Verification Harness:** `run_tests.sh` (baseline in `tests/expected.txt`)  
**Status:** simulation only. The core was rewritten for rising-edge synchronous memories; FPGA timing, area and board scores are **pending**.

---

## 1. Testing Requirements & Verification Methodology

| Verification Domain | Testing Requirement | Methodology / Tool | Pass / Fail Criteria | Verification Status |
| :--- | :--- | :--- | :--- | :---: |
| **SoC and peripherals** | Smoke program, interrupts, peripherals, with negative controls. | `build.sh` (Verilator) | `tohost` value as expected, no assertion error | **PASS** |
| **Privilege, PMP, traps** | One program per rule, each written from a defect found in an earlier version. | `run_directed.sh` | Program writes 1 to `tohost` | **PASS** |
| **RTOS** | Preemptive FreeRTOS demo completes; stalls when the tick is off. | `run_rtos.sh` | Demo reports PASS; control does not | **PASS** |
| **Random programs** | Every retired instruction, store and trap (cause, `tval`) equals an independent instruction-set model. | Lockstep simulation (not in this repository) | Zero mismatches | **PASS** (§3) |
| **ISA tests** | Upstream `riscv-tests`. | RTL simulation (suite not in this repository) | Every executed test writes 1 to `tohost` | see §3 |
| **Architecture tests** | `riscv-arch-test`. | — | — | **NOT RUN on the current core** |
| **Formal proof** | riscv-formal properties. | — | — | **NOT COVERED** (no RVFI port) |
| **Debug** | — | — | — | **NOT IMPLEMENTED** (no debug module) |
| **FPGA timing and area** | — | Vivado | — | **PENDING** |

---

## 2. Automated Regression Test Targets (`tests/expected.txt`)

`run_tests.sh` runs these scripts and compares exit code and PASS/FAIL line counts with the baseline:

| Script | What it tests | PASS lines |
| :--- | :--- | :---: |
| `build.sh` | 16 SoC programs: ALU, traps, timer/PLIC/CLIC interrupts, GPIO, PWM, WDT, SPI, Keccak, with 8 negative controls | 17 |
| `run_directed.sh` | @@ND@@ assembly programs in `sw/directed/` | @@ND@@ |
| `run_rtos.sh` | FreeRTOS demo and the no-tick control | 2 |

`run_directed.sh` and `run_rtos.sh` need a RISC-V GCC (`RISCV_TC`).

---

## 3. RISC-V ISA and Architecture Test Suites

@@ISA@@
---

## 4. Benchmark Characterization & Measured Performance Values

Simulation of `fpga/arty_bench` (rising-edge block RAM, no wait states), GCC 14.2.0, unmodified EEMBC sources.
These are short runs: all CRCs match, but CoreMark requires at least 10 seconds for a reportable score.
Board results are **pending**.

| Benchmark | Architecture string | Simulated |
| :--- | :--- | :---: |
| CoreMark 1.0 (10 iterations) | `rv32im_zicsr` | @@CM@@ CoreMark/MHz |
| CoreMark 1.0 (10 iterations) | `rv32imc_zicsr` | @@CMC@@ CoreMark/MHz |
| Dhrystone 2.1 (2,000 runs, no inlining) | `rv32im_zicsr` | @@DH@@ DMIPS/MHz |

Flags: CoreMark `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`;
Dhrystone `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`.

The previous core (falling-edge block RAM, 40 MHz on the Arty A7-100T) measured 3.755 CoreMark/MHz and 1.683 DMIPS/MHz.
The new pipeline gives up a few percent per MHz so that no path is limited to half a clock period.

### 1. Workload Scope & Repertoire Disclosures

| Workload Domain | Candidate Benchmark | Status in Repository Repertoire | Architectural Context |
| :--- | :--- | :---: | :--- |
| **Memory Streaming** | STREAM (Copy, Scale, Add, Triad) | *Not in Bare-Metal Repertoire* | No standalone bare-metal memory streaming harness in repository;  |
| **Edge Machine Learning** | MLPerf Tiny (Keyword Spotting) | *Not in Bare-Metal Repertoire* | No bare-metal neural network inference runtime packaged in repository; the `DOT8` instruction exists but no inference benchmark has been run. |
| **Digital Signal Processing** | DSP (FIR Filter, IIR Biquad, Radix-2 FFT) | *Not in Bare-Metal Repertoire* | No standalone DSP testbench packaged in repo; MAC operations verified via ALU/hardware multiplier testbenches. |
| **Cryptographic Security** | Symmetric / Hash Acceleration (AES, SHA-256) | *Not in Bare-Metal Repertoire* | Cryptographic algorithms execute as software routines using standard integer instruction set. |

---

## 5. Per-Instruction Latencies & Pipeline Hazard Budgets

| Instruction / hazard | Cycles | Mechanism |
| :--- | :--- | :--- |
| ALU, shifts, LUI/AUIPC, CSR | 1 | EX/MEM and MEM/WB forwarding, no bubble for dependent code |
| Load, store | 1 | Address in EX, data in MEM; one bubble if the next instruction uses a load |
| Load, store under an active PMP | 2 | S/U-mode, `MPRV`, or any locked entry |
| MUL, MULH*, DOT8, CLZ/CTZ/CPOP | 1 | Result in MEM; one bubble if the next instruction uses it |
| DIV, REM | up to 35 | One bit per cycle, skipping the dividend's leading zeros |
| Predicted branch, jump, return | 1 | Target buffer, direction counters, return stack |
| JAL, return or predicted-taken branch missing from the target buffer | 2 | Redirect from ID |
| Misprediction, trap, xRET, FENCE.I, PMP CSR write | 4 | Registered redirect from EX |
| AMO read-modify-write | 3 | Read, modify, write in MEM |

These follow from the RTL; they are design values, not a measured latency table.

---

## 6. Physical FPGA Implementation & Resource Characterization (Digilent Arty A7-100T)

**Pending.** The current core has not been synthesized. Earlier figures (12,580 LUTs, 1,850 FFs, 12 DSPs)
belong to the previous core.

---

## 7. Negative Controls

Negative controls confirm that the test harnesses detect bugs and faults rather than passing trivially:

- **Negative Control Verification:** 8 negative control defect gates verified: Timer-IRQ neg, PLIC neg, CLIC neg-level, CLIC neg-en, GPIO neg, PWM neg, WDT neg, SPI neg (all caught with tohost=2).

---

## 8. Reproducibility

`./run_tests.sh` reproduces §2 from this repository. `riscv-tests` and the random lockstep model used in §3
are not part of it. `fpga/arty_bench/sw/build.sh` and `fpga/arty_bench/sim.sh` reproduce §4.
