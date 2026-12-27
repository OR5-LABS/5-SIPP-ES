# Verification & Test Report — 5-SIPP-ES

**Core Identity:** 5-SIPP-ES — 32-bit Microcontroller SoC with RV32IMAC Core, Advanced Interrupts & CLIC  
**Target Architecture:** `RV32IMAC + Zicsr + Zbb + Zcb + CLIC`  
**Pipeline Microarchitecture:** 5-Stage In-Order Single-Issue Pipeline (IF/ID/EX/MEM/WB, branch prediction, M/S/U privilege), synchronous-read memories, CLIC-style vectored preemptive interrupts  
**Target FPGA Platform:** Digilent Arty A7-100T (`xc7a100tcsg324-1`)  
**Verification Harness:** `run_tests.sh` (baseline in `tests/expected.txt`)  
**Status:** RTL commit `179ab18`: board scores at 95 MHz, certification tests 305 of 305, 2 million instructions of random lockstep, directed tests and FreeRTOS demo pass.

---

## Test Summary

Every test run on the present core. "Formal" means that the checked property holds for every program and memory content, up to the stated number of cycles, or without limit where it says proven.

| Test | Method | Result | Record |
| :--- | :--- | :--- | :--- |
| SoC programs: ALU, traps, timer, PLIC and CLIC interrupts, GPIO, PWM, watchdog, SPI, Keccak | simulation | 16 of 16, 8 negative controls caught |  |
| Directed privilege, PMP, trap and interrupt programs | simulation | 26 of 26 |  |
| FreeRTOS demo, and its control without a tick | simulation | pass; control stalls |  |
| RISC-V architecture tests, `riscv-arch-test` `ff048d2`, Sail 0.17.1 | simulation | 305 of 305 | [certification_179ab18.txt](verif/results/certification_179ab18.txt) |
| Upstream `riscv-tests` `d11abcf` | simulation | 100 of 103 |  |
| Random lockstep: M, S and U mode, PMP, interrupts, CLIC, `DOT8` | simulation | 2,000,000 instructions, 205,730 traps, 76,785 interrupts, 0 mismatches |  |
| Divider unit against C arithmetic | simulation | 8,000,400 divides, 0 wrong |  |
| `riscv-formal`: consistency, instructions, bit manipulation | formal | 95 of 95 within 12 to 14 cycles | [formal_179ab18.txt](verif/results/formal_179ab18.txt) |
| Planted bug, same formal check | formal | found; the unmodified core passes | |
| CoreMark and Dhrystone at 95 MHz | board | validated | [results](fpga/arty_bench/results/) |

---

## 1. Testing Requirements & Verification Methodology

| Verification Domain | Testing Requirement | Methodology / Tool | Pass / Fail Criteria | Verification Status |
| :--- | :--- | :--- | :--- | :---: |
| **SoC and peripherals** | Smoke program, interrupts, peripherals, with negative controls. | `build.sh` (Verilator) | `tohost` value as expected, no assertion error | **PASS** |
| **Privilege, PMP, traps** | One program per rule, each written from a defect found in an earlier version. | `run_directed.sh` | Program writes 1 to `tohost` | **PASS** |
| **RTOS** | Preemptive FreeRTOS demo completes; stalls when the tick is off. | `run_rtos.sh` | Demo reports PASS; control does not | **PASS** |
| **Random programs** | Every retired instruction, store and trap (cause, `tval`) equals an independent instruction-set model. | `verif/lockstep/run.sh` | Zero mismatches | **PASS** (§3) |
| **ISA tests** | Upstream `riscv-tests`. | RTL simulation (suite not in this repository) | Every executed test writes 1 to `tohost` | see §3 |
| **Architecture tests** | RISC-V certification tests (`riscv-arch-test`), expected values from the Sail model. | RTL simulation (suite not in this repository) | Every selected test reports PASSED | see §3 |
| **Bounded formal checks** | riscv-formal: no counterexample from reset within the depth. | riscv-formal through a harness on internal signals (no RVFI port) | Every check passes | **PASS**, 95 of 95 at depth 12 to 14 ([details](verif/results/formal_179ab18.txt)) |
| **Debug** | — | — | — | **NOT IMPLEMENTED** (no debug module) |
| **FPGA timing and area** | Timing met at the published clock. | Vivado 2023.2, Arty A7-100T | No negative slack | **PASS** (95 MHz, §6) |

---

## 2. Automated Regression Test Targets (`tests/expected.txt`)

`run_tests.sh` runs these scripts and compares exit code and PASS/FAIL line counts with the baseline:

| Script | What it tests | PASS lines |
| :--- | :--- | :---: |
| `build.sh` | 16 SoC programs: ALU, traps, timer/PLIC/CLIC interrupts, GPIO, PWM, WDT, SPI, Keccak, with 8 negative controls | 17 |
| `run_directed.sh` | 26 assembly programs in `sw/directed/` | 26 |
| `run_rtos.sh` | FreeRTOS demo and the no-tick control | 2 |

`run_directed.sh` and `run_rtos.sh` need a RISC-V GCC (`RISCV_TC`).

---

## 3. RISC-V ISA and Architecture Test Suites

### riscv-tests

Suites `rv32ui um ua uc uzbb uzcb mi si` (upstream commit `d11abcf`), run on the RTL with a RAM-only testbench:
**100 of 103 pass.**

| Failing test | Reason |
| :--- | :--- |
| `rv32ui/ma_data` | Needs misaligned loads/stores without a trap; this core raises address-misaligned |
| `rv32si/dirty` | Needs virtual memory; this core has no MMU |
| `rv32mi/illegal` | Expects `SFENCE.VMA` to trap on a core without virtual memory. The specification allows that but does not require it; here it is a no-op |

### Random lockstep

[verif/lockstep](verif/lockstep/run.sh) compares every retired instruction, store and trap with an independent
instruction-set model: M/S/U modes, delegation, `MPRV`, PMP on code and data, interrupts, CLIC, WFI,
self-modifying code and data wait states. On this version of the RTL: **2,000,000 instructions, 0 mismatches**, with
205,730 traps, 76,785 interrupts and 6,219 `WFI` in U-mode. The model also requires the
highest-priority pending interrupt; swapping two priorities in the RTL is detected.

### Certification tests (riscv-arch-test `ff048d2`, Sail 0.17.1)

RTL commit `179ab18`, simulation: **305 of 305 pass** (unprivileged 126, privileged 179, of which PMP 72 and interrupts 47).
The first run, on commit `10ecb3a`, passed
296 of 305 and found two defects: `WFI` in U-mode could wait forever, and `mstatus.MXR` and `TVM` were writable although
there is no address translation. Details: [verif/results/certification_179ab18.txt](verif/results/certification_179ab18.txt).

### Defects found in the previous core

Each has a program in `sw/directed/` that fails on the previous core and passes now.

| Program | Defect |
| :--- | :--- |
| `load_amo` | A load directly followed by an AMO received the AMO's old memory value |
| `irq_during_wait` | An interrupt arriving while a load waited for memory was lost, with interrupts left disabled |
| `ecall_after_load` | A trap behind a waiting load was taken twice: wrong `mcause` and `MPP` |
| `clic_csr_once` | A CSR instruction interrupted by the CLIC executed twice |
| `clic_mie` | The CLIC interrupted M-mode code with `mstatus.MIE` = 0 |
| `pmp_fetch`, `pmp_fetch_span` | Instruction fetch was not checked by the PMP |
| `pmp_napot` | NAPOT regions covered only the lower half of their size |
| `pmp_tor_lock` | The lower bound of a locked TOR region could be changed |
| `mprv`, `mpp_warl` | `MPRV` missing; `MPP` accepted the reserved mode 2 |
| `csr_illegal` | Accesses to CSRs that do not exist did not trap |
| `mip_seip`, `irq_priority` | `mip.SEIP` could not be written by M-mode, so firmware could not raise it |
| `csr_warl` | `pmpcfg` kept reserved bits and the reserved R=0/W=1 encoding; `medeleg` kept bits of exceptions that cannot occur; `mhpmcounter3..6` counted although no event was selected |
| `minstret_read` | An instruction reading `minstret` was not counted |
| `uart_baud` | The low byte of the baud divisor could not be written |
| `wdt_reset` | The watchdog's reset request was not connected |

Two more were not testable as programs: GPIO, SPI and PWM signals never left the SoC, and the FreeRTOS demo was built
with a port variant that has no tick timer, so it stopped at the first tick.
---

## 4. Benchmark Characterization & Measured Performance Values

### Board results

Measured on a Digilent Arty A7-100T at 95 MHz (RTL commit `179ab18`), code and data in on-chip block RAM, GCC 14.2.0.

| Benchmark | Per MHz | At 95 MHz |
| :--- | :---: | :---: |
| **CoreMark 1.0**, `rv32im` | **3.659 CoreMark/MHz** | 347.6 CoreMark |
| **Dhrystone 2.1** (500,000 runs, no inlining) | **1.725 DMIPS/MHz** | 163.8 DMIPS |

CoreMark ran 4,750 iterations (13.7 s) with the unmodified EEMBC sources. Board output and timing: [fpga/arty_bench/results/](fpga/arty_bench/results/). To reproduce, see [fpga/arty_bench/](fpga/arty_bench/). Scores built with other flags or memory systems are not directly comparable.

### Simulation (short runs)

Simulation of `fpga/arty_bench` (rising-edge block RAM, no wait states), GCC 14.2.0, unmodified EEMBC sources.
These are short runs: all CRCs match, but CoreMark requires at least 10 seconds for a reportable score.

| Benchmark | Architecture string | Simulated |
| :--- | :--- | :---: |
| CoreMark 1.0 (10 iterations) | `rv32im_zicsr` | 3.659 CoreMark/MHz |
| CoreMark 1.0 (10 iterations) | `rv32imc_zicsr` | 3.515 CoreMark/MHz |
| Dhrystone 2.1 (20,000 runs, no inlining) | `rv32im_zicsr` | 1.724 DMIPS/MHz |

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
| Load, store under an active PMP | 3 | S/U-mode, `MPRV`, or any locked entry |
| MUL, MULH*, DOT8, CLZ/CTZ/CPOP | 1 | Result in MEM; one bubble if the next instruction uses it |
| DIV, REM | 3 - 20 | Two quotient bits per cycle, dividend aligned to the divisor first |
| Predicted branch, jump, return | 1 | Target buffer, direction counters, return stack |
| JAL, return or predicted-taken branch missing from the target buffer | 2 | Redirect from ID |
| Misprediction, trap, xRET, FENCE.I, PMP CSR write | 4 | Registered redirect from EX |
| AMO read-modify-write | 3 | Read, modify, write in MEM |

These follow from the RTL; they are design values, not a measured latency table.

---

## 6. Physical FPGA Implementation & Resource Characterization (Digilent Arty A7-100T)

Core alone, from the 95 MHz implementation of the benchmark design (RTL commit `179ab18`, Vivado 2023.2, WNS +0.120 ns):

| LUTs | of these LUTRAM | Registers | Block RAM | DSP |
| :---: | :---: | :---: | :---: | :---: |
| 5,948 | 254 | 2,102 | 0 | 4 |

Report: [fpga/arty_bench/results/](fpga/arty_bench/results/).

---

## 7. Negative Controls

Negative controls confirm that the test harnesses detect bugs and faults rather than passing trivially:

- **Negative Control Verification:** 8 negative control defect gates verified: Timer-IRQ neg, PLIC neg, CLIC neg-level, CLIC neg-en, GPIO neg, PWM neg, WDT neg, SPI neg (all caught with tohost=2).

---

## 8. Reproducibility

`./run_tests.sh` reproduces §2 from this repository. `verif/lockstep/run.sh <first seed> <seeds>`
reproduces the lockstep runs. `riscv-tests` is not part of this repository. `fpga/arty_bench/sw/build.sh` and `fpga/arty_bench/sim.sh` reproduce §4.
