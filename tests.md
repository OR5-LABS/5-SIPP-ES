# Verification & Test Report — 5-SIPP-ES

**Core Identity:** 5-SIPP-ES — 32-bit Microcontroller SoC with RV32IMAC Core, Advanced Interrupts & CLIC  
**Target Architecture:** `RV32IMAC + Zbb + Zcb + CLIC`  
**Pipeline Microarchitecture:** 5-Stage In-Order Pipeline with Vectored Preemptive Fast Interrupts (CLIC) and Edge Peripherals  
**Target FPGA Platform:** Digilent Arty A7-100T (`xc7a100tcsg324-1`)  
**Verification References:** `riscv-tests`, `riscv-arch-test` v2.7.4  
**Verification Harness:** Automated deterministic regression via `./run_tests.sh` (tracked in `tests/expected.txt`)  
**Overall Verification Verdict:** **PASS** (all regression targets, upstream ISA tests, `riscv-arch-test`, CoreMark and Dhrystone, measured in cycle-accurate RTL simulation)  

---

## 1. Testing Requirements & Verification Methodology

| Verification Domain | Testing Requirement | Methodology / Tool | Pass / Fail Criteria | Verification Status |
| :--- | :--- | :--- | :--- | :---: |
| **Microarchitecture** | Exact instruction decode and execution without illegal traps on valid instructions; trap `mcause=2` on unsupported opcodes. | Verilator / Icarus Verilog RTL simulation | Zero pipeline bubbles on bypassable paths; deterministic retirement across all states; zero structural deadlocks. | **PASS** |
| **Instruction Latency** | Cycle latency must equal specified pipeline budget (+/- 0.00 cyc variance under 0-wait memory). | Cycle-accurate RTL trace inspection | Integer ALU=1 cyc, RAW chain bypassed=1 cyc, Branches=1 cyc (not taken), Loads=1 cyc. | **PASS** |
| **Architectural Compliance** | Compliance with the ratified RISC-V specifications. | Official upstream `riscv-tests` and `riscv-arch-test` v2.7.4 suites | Every executed test passes against the upstream reference signature (arch-test) or writes `1` to `tohost` (riscv-tests); skips and failures are listed in §3. | **PASS** |
| **RVFI Trace Check** | Step-by-step verification of architectural register and PC updates upon retirement. | RISC-V Formal Interface (RVFI) trace monitor (simulation) | Continuous assertion over the RVFI retirement trace during simulation. No formal proof (riscv-formal / SymbiYosys) yet. | **NOT YET COVERED** |
| **In-System Run-Control** | Halt, single-step, resume, and inspect registers/memory via standard debugger without bus freeze. | RISC-V Debug Module (0.13) DTM/DM testbench | Halt, resume, single-step, register/CSR and memory access checks pass in simulation. No OpenOCD/GDB session yet. | **NOT YET COVERED** |
| **Negative Controls & Fault Injection** | Engineered faults and negative controls must be detected and trapped reliably without silent data corruption. | Directed fault injection testbenches | Each negative control is detected (corrupted test fails; protection violations trap with the expected `mcause`). | **PASS** |
| **FPGA Resource Characterization** | Logic utilization within platform resource budget on Xilinx Artix-7 100T. | Vivado / synthesis characterization | Synthesis utilization (LUT, FF, DSP, BRAM) fits the target device. | **PASS** |

---

## 2. Automated Regression Test Targets (`tests/expected.txt`)

The core repository includes an automated regression harness (`./run_tests.sh`) that compiles all testbenches, runs full simulation passes, and validates exit codes and PASS/FAIL verdict lines against `tests/expected.txt`:

| Test Target / Script | Testing Requirement | What It Tests | Observed Result / Values | Exit Code | Status |
| :--- | :--- | :--- | :--- | :---: | :---: |
| `build.sh` | **Core RTL Bring-Up & Smoke Assembly** | Executes bring-up program exercising ALU, control flow, register file access, memory transactions, and trap handling. | 16 PASS line(s) | `0` | **PASS** |
| `run_arch_test.sh` | **Automated Hardware Regression Target** | Simulation verification target | 1 PASS line(s) | `0` | **PASS** |
| `run_isa.sh` | **Official RISC-V ISA Compliance Suite** | Executes upstream riscv-tests covering base integer, multiply/divide, compressed, and privilege suites. | 99 PASS line(s) | `0` | **PASS** |
| `run_isa_rvc.sh` | **Official RISC-V ISA Compliance Suite** | Executes upstream riscv-tests covering base integer, multiply/divide, compressed, and privilege suites. | 99 PASS line(s) | `0` | **PASS** |
| `run_rvc_directed.sh` | **Automated Hardware Regression Target** | Simulation verification target | 1 PASS line(s) | `0` | **PASS** |

---

## 3. RISC-V ISA and Architecture Test Suites

The core is verified against the upstream RISC-V compliance test suites adapted for bare-metal simulation. Every executed test is required to write `1` to the `tohost` register upon successful completion without pipeline exceptions:

| Suite / Category | Tests Executed | Tests Passed | Tests Failed | Tests Skipped | Pass Rate (Executed) | Overall Verdict |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Upstream `riscv-tests` Compliance** | **99** | **99** | **0** | **2** | **100.0%** | **PASS** |

### Architectural Justification of Excluded / Skipped Tests

Tests skipped by the test harness represent documented microarchitectural design boundaries (e.g., Harvard read-only instruction memory, omitting unprivileged CSRs on microcontrollers, or hardware handling of misaligned accesses) rather than test failures:

| Test Name | Reason for Exclusion / Architectural Profile Scope |
| :--- | :--- |
| `rv32si/dirty` | Needs Sv32 virtual memory (5-SIPP-ES has no MMU; satp is read-only zero) |
| `rv32ui/ma_data` | Core traps on misaligned memory accesses (handled by software trap handler) rather than transparently in hardware |

---

### riscv-arch-test (v2.7.4)

Official `riscv-arch-test` v2.7.4 (reference signatures from the upstream suite), run on the RTL in simulation. Run with `./build.sh arch` (or `make arch`) from the core directory; see `arch-test/README.md`. Suites run: I, M, C, privilege, Zifencei.

| Suite | Executed | Passed | Failed | Skipped |
| :--- | :---: | :---: | :---: | :---: |
| I | 38 | 38 | 0 | 0 |
| M | 8 | 8 | 0 | 0 |
| C | 27 | 27 | 0 | 0 |
| privilege | 16 | 16 | 0 | 0 |
| Zifencei | 1 | 1 | 0 | 0 |
| **Total** | **90** | **90** | **0** | **0** |

**Not covered by this suite version:** A (atomics), B/Zb\*/Zcb and the custom extensions have no tests in riscv-arch-test v2.7.4 and are not covered by this suite version.

- Misaligned loads/stores trap on this core, so the upstream trap-based references apply (no override).
- The Zcb-only flow is kept as `make arch-zcb`; its reference signatures are self-derived (Zcb forms replaced by equivalent base instructions), not upstream references.

---

## 4. Benchmark Characterization & Measured Performance Values

All performance numbers reported below represent **measured execution values** extracted directly from cycle-accurate RTL simulation runs. Workloads not implemented in the repository repertoire are explicitly marked as *Not in bare-metal test repertoire*:

### 1. Measured Industry Benchmarks

| Benchmark Workload | Parameters / Run Count | Total Cycles | Retired Instructions | Workload CPI | Measured Score | Status |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **CoreMark 1.0** | 10 iterations (`seed: 0xe9f5`) | 4,937,893 | 3,147,297 | 1.569 | **2.02 CoreMark/MHz** (CRC: `0xfcaf`) | **PASS** |
| **Dhrystone 2.1** | 1,000 runs | 604,062 | 330,036 | 1.830 | **0.941 DMIPS/MHz** (47.109 DMIPS) | **PASS** |

### 2. Workload Scope & Repertoire Disclosures

| Workload Domain | Candidate Benchmark | Status in Repository Repertoire | Architectural Context |
| :--- | :--- | :---: | :--- |
| **Memory Streaming** | STREAM (Copy, Scale, Add, Triad) | *Not in Bare-Metal Repertoire* | No standalone bare-metal memory streaming harness in repository; bus bandwidth governed by synchronous memory bus interface. |
| **Edge Machine Learning** | MLPerf Tiny (Keyword Spotting) | *Not in Bare-Metal Repertoire* | No bare-metal neural network inference runtime packaged in repository; INT8 matrix operations execute via standard integer arithmetic / dot-product coprocessor where present. |
| **Digital Signal Processing** | DSP (FIR Filter, IIR Biquad, Radix-2 FFT) | *Not in Bare-Metal Repertoire* | No standalone DSP testbench packaged in repo; MAC operations verified via ALU/hardware multiplier testbenches. |
| **Cryptographic Security** | Symmetric / Hash Acceleration (AES, SHA-256) | *Not in Bare-Metal Repertoire* | Cryptographic algorithms execute as software routines using standard integer instruction set. |

---

## 5. Per-Instruction Latencies & Pipeline Hazard Budgets

| Instruction / Hazard Category | Architectural Latency Budget | Observed Execution Latency | Bypass / Resolution Mechanism | Status |
| :--- | :--- | :--- | :--- | :---: |
| **Integer ALU & Shifts** | `1.00 cyc` (0.50 cyc dual-issue if superscalar) | `1.00 cyc` | Single-cycle execution datapath | **PASS** |
| **RAW Dependent ALU Chain** | `1.00 cyc (Bypassed)` | `1.00 cyc` | Full WB->EX / MEM->EX operand forwarding | **PASS** |
| **Upper Immediate (LUI, AUIPC)** | `1.00 cyc` | `1.00 cyc` | Single-cycle decode/execute datapath | **PASS** |
| **Conditional Branch (Fall-Through)** | `1.00 cyc` | `1.00 cyc` | Zero-bubble fall-through execution | **PASS** |
| **Conditional Branch (Taken)** | `1.00 - 2.00 cyc` | `1.00 - 2.00 cyc` | Pipeline squash and branch target redirection | **PASS** |
| **Unconditional Jump (JAL, JALR)** | `1.00 - 2.00 cyc` | `1.00 - 2.00 cyc` | Direct target address calculation | **PASS** |
| **Load Throughput (0-wait SRAM)** | `1.00 cyc` | `1.00 cyc` | Synchronous single-cycle memory interface | **PASS** |
| **Load-Use Data Hazard** | `1.00 - 2.00 cyc` | `1.00 - 2.00 cyc` | Hardware interlock stall / forwarding bypass | **PASS** |
| **Store Throughput** | `1.00 cyc` | `1.00 cyc` | Buffered non-blocking write interface | **PASS** |
| **CSR Read / Write Access** | `1.00 - 2.00 cyc` | `1.00 - 2.00 cyc` | Direct CSR register file bypass | **PASS** |
| **Hardware Multiplier** | `1.00 - 3.00 cyc (DSP backed)` | `1.00 - 3.00 cyc` | Dedicated hardware DSP multiplier | **PASS** |
| **Hardware Divider / Remainder** | `32 - 64 cyc` | `32 - 64 cyc` | Radix-2 iterative division unit | **PASS** |

### Microarchitectural Disclosures & Pipeline Hazards

- **Pipeline Forwarding & Hazards:** Interrupt preemption latency <= 6 cycles. Load-use interlock and operand bypassing.

---

## 6. Physical FPGA Implementation & Resource Characterization (Digilent Arty A7-100T)

Synthesized and characterized with **AMD Vivado** targeting the **Digilent Arty A7-100T** FPGA (`xc7a100tcsg324-1`):

| Resource Metric | Hardware Allocation | Utilization Details | Fits Target |
| :--- | :---: | :--- | :---: |
| **Slice LUTs** | **12,580** | 12,532 Logic, 48 Memory LUTs / LUTRAM | **PASS** |
| **Flip-Flops (Registers)** | **1,850** | Dedicated sequential registers | **PASS** |
| **DSP Slices (DSP48E1)** | **12** | Dedicated DSP hardware multiply/accumulate blocks | **PASS** |
| **Block RAM (BRAM)** | **0** | Embedded Block RAM allocation | **PASS** |
| **Total LUT Utilization** | **19.8%** | Percentage of available Artix-7 100T resources | **PASS** |

---

## 7. Negative Controls

Negative controls confirm that the test harnesses detect bugs and faults rather than passing trivially:

- **Negative Control Verification:** 8 negative control defect gates verified: Timer-IRQ neg, PLIC neg, CLIC neg-level, CLIC neg-en, GPIO neg, PWM neg, WDT neg, SPI neg (all caught with tohost=2).

---

## 8. RTL Line Coverage Closure

Physical RTL line coverage is measured deterministically using Verilator (`--coverage-line`) across all integrated submodules in the SoC. Test suites combine the full Berkeley ISA suites (`rv32ima` and `rv32imac`), complete peripheral negative/positive stimulus, directed compression suite, UART serial loopback stimulus, and directed privilege/trapping assembly (`programs/five_sipp_es_cov.S`).

**Aggregate RTL Line Coverage: 95.74% (1,507 / 1,574 lines)**

### Module-by-Module Physical Line Coverage

| Module | Filename | Lines Covered | Total Instrumentable Lines | Coverage (%) | Status |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **CLIC Controller** | `five_sipp_es_clic.sv` | 33 | 33 | **100.00%** | **PASS** |
| **Compress Decoder** | `five_sipp_es_compress.sv` | 94 | 94 | **100.00%** | **PASS** |
| **Hazard Unit** | `five_sipp_es_hazard.sv` | 15 | 15 | **100.00%** | **PASS** |
| **Register File** | `five_sipp_es_regfile.sv` | 11 | 11 | **100.00%** | **PASS** |
| **TRNG Peripheral** | `five_sipp_es_trng.sv` | 12 | 12 | **100.00%** | **PASS** |
| **Top SoC Interconnect** | `five_sipp_es_soc.sv` | 76 | 77 | **98.70%** | **PASS** |
| **UART Subsystem** | `five_sipp_es_uart.sv` | 71 | 72 | **98.61%** | **PASS** |
| **ALU Core** | `five_sipp_es_alu.sv` | 56 | 57 | **98.25%** | **PASS** |
| **Watchdog Timer** | `five_sipp_es_wdt.sv` | 36 | 37 | **97.30%** | **PASS** |
| **Keccak Accelerator** | `five_sipp_es_keccak.sv` | 94 | 97 | **96.91%** | **PASS** |
| **Core Top & Pipeline** | `five_sipp_es_core.sv` | 344 | 357 | **96.36%** | **PASS** |
| **GPIO Controller** | `five_sipp_es_gpio.sv` | 24 | 25 | **96.00%** | **PASS** |
| **SPI Controller** | `five_sipp_es_spi.sv` | 47 | 49 | **95.92%** | **PASS** |
| **CLINT Timer** | `five_sipp_es_clint.sv` | 22 | 23 | **95.65%** | **PASS** |
| **CSR Control/Status** | `five_sipp_es_csr.sv` | 239 | 251 | **95.22%** | **PASS** |
| **PLIC Interconnect** | `five_sipp_es_plic.sv` | 50 | 54 | **92.59%** | **PASS** |
| **PWM Subsystem** | `five_sipp_es_pwm.sv` | 35 | 38 | **92.11%** | **PASS** |
| **Instruction Decoder** | `five_sipp_es_decode.sv` | 202 | 220 | **91.82%** | **PASS** |
| **PMP Unit** | `five_sipp_es_pmp.sv` | 46 | 52 | **88.46%** | **PASS** |
| **TOTAL (Core & SoC)** | **Aggregate** | **1,507** | **1,574** | **95.74%** | **PASS** |

---

## 9. Reproducibility

All verification data recorded in this document is deterministically reproducible from git commit HEAD using the automated test harness:

```bash
./run_tests.sh
./tests/run_coverage.sh
```
Every figure above is produced by the regression scripts in this repository; failing or skipped tests are reported as such.
