# Verification & Test Report — 5-SIPP-ES

**Core Identity:** 5-SIPP-ES — 32-bit Microcontroller SoC with RV32IMAC Core, Advanced Interrupts & CLIC  
**Target Architecture:** `RV32IMAC + Zicsr + Zbb + Zcb + CLIC`  
**Pipeline Microarchitecture:** 5-Stage In-Order Single-Issue Pipeline (IF/ID/EX/MEM/WB, branch prediction, M/S/U privilege), synchronous-read memories, CLIC-style vectored preemptive interrupts  
**Target FPGA Platform:** Digilent Arty A7-100T (`xc7a100tcsg324-1`)  
**Verification Harness:** `run_tests.sh` (baseline in `tests/expected.txt`)  
**Status:** RTL commit `23da341`: board scores at 100 MHz, certification tests 305 of 305, 3 million instructions of random lockstep and 2.9 million against Spike, directed tests and FreeRTOS demo pass.

---

## Test Summary

Every test run on the present core, RTL commit `23da341`, where no other commit is named. "Formal" means that the checked property holds for every program and memory content, up to the stated number of cycles, or without limit where it says proven.

| Test | Method | Result | Record |
| :--- | :--- | :--- | :--- |
| SoC programs: ALU, traps, timer, PLIC and CLIC interrupts, GPIO, PWM, watchdog, SPI, Keccak | simulation | 16 of 16, 8 negative controls caught |  |
| Directed privilege, PMP, trap and interrupt programs | simulation | 28 of 28 |  |
| FreeRTOS demo, and its control without a tick | simulation | pass; control stalls |  |
| RISC-V architecture tests, `riscv-arch-test` `ff048d2`, Sail 0.17.1 | simulation | 305 of 305 | [verification_23da341.txt](verif/results/verification_23da341.txt) |
| Upstream `riscv-tests` `d11abcf` | simulation | 100 of 103 | [verification_23da341.txt](verif/results/verification_23da341.txt) |
| Every 16-bit and 32-bit instruction code, in every mode where the answer can differ: legal or illegal | simulation | 0 wrong | [verification_23da341.txt](verif/results/verification_23da341.txt) |
| Random lockstep: M, S and U mode, PMP, interrupts, CLIC, `DOT8` | simulation | 2,980,918 instructions, 296,921 traps, 113,912 interrupts, 0 mismatches | [verification_23da341.txt](verif/results/verification_23da341.txt) |
| Random programs compared with Spike `7d673bd`: M, S and U mode, PMP, interrupts | simulation | 2,937,207 instructions, no difference beyond those the specification allows | [verification_23da341.txt](verif/results/verification_23da341.txt) |
| Decoding bugs planted one at a time, the one of the previous release among them | simulation | 7 of 7 found | [verification_23da341.txt](verif/results/verification_23da341.txt) |
| Divider unit against C arithmetic (file unchanged since commit `972d402`) | simulation | 8,000,400 divides, 0 wrong |  |
| `riscv-formal`: consistency, instructions, bit manipulation | formal | 95 of 95 within 12 to 14 cycles | [formal_23da341.txt](verif/results/formal_23da341.txt) |
| Planted bug, same formal check | formal | found; the unmodified core passes | |
| CoreMark and Dhrystone at 100 MHz | board | validated | [results](fpga/arty_bench/results/) |

---

## 1. Testing Requirements & Verification Methodology

| Verification Domain | Testing Requirement | Methodology / Tool | Pass / Fail Criteria | Verification Status |
| :--- | :--- | :--- | :--- | :---: |
| **SoC and peripherals** | Smoke program, interrupts, peripherals, with negative controls. | `build.sh` (Verilator) | `tohost` value as expected, no assertion error | **PASS** |
| **Privilege, PMP, traps** | One program per rule, each written from a defect found in an earlier version. | `run_directed.sh` | Program writes 1 to `tohost` | **PASS** |
| **RTOS** | Preemptive FreeRTOS demo completes; stalls when the tick is off. | `run_rtos.sh` | Demo reports PASS; control does not | **PASS** |
| **Random programs** | Every retired instruction, store and trap (cause, `tval`) equals an independent instruction-set model, and Spike. | `verif/lockstep/run.sh`, `verif/spike/run.sh` | Zero mismatches | **PASS** (§3) |
| **ISA tests** | Upstream `riscv-tests`. | RTL simulation (suite not in this repository) | Every executed test writes 1 to `tohost` | see §3 |
| **Architecture tests** | RISC-V certification tests (`riscv-arch-test`), expected values from the Sail model. | RTL simulation (suite not in this repository) | Every selected test reports PASSED | see §3 |
| **Bounded formal checks** | riscv-formal: no counterexample from reset within the depth. | riscv-formal through a harness on internal signals (no RVFI port) | Every check passes | **PASS**, 95 of 95 at depth 12 to 14 ([details](verif/results/formal_23da341.txt)) |
| **Debug** | — | — | — | **NOT IMPLEMENTED** (no debug module) |
| **FPGA timing and area** | Timing met at the published clock. | Vivado 2023.2, Arty A7-100T | No negative slack | **PASS** (100 MHz, §6) |

---

## 2. Automated Regression Test Targets (`tests/expected.txt`)

`run_tests.sh` runs these scripts and compares exit code and PASS/FAIL line counts with the baseline:

| Script | What it tests | PASS lines |
| :--- | :--- | :---: |
| `build.sh` | 16 SoC programs: ALU, traps, timer/PLIC/CLIC interrupts, GPIO, PWM, WDT, SPI, Keccak, with 8 negative controls | 17 |
| `run_directed.sh` | 28 assembly programs in `sw/directed/` | 28 |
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
self-modifying code, codes that differ from a defined one only in a field that must be zero, and data wait states. On this
version of the RTL: **2,980,918 instructions, 0 mismatches**, with 296,921 traps and 113,912 interrupts. The model also
requires the highest-priority pending interrupt; swapping two priorities in the RTL is detected (checked at commit `179ab18`).

[verif/spike](verif/spike/run.sh) runs random programs on the core and on Spike at the same time and compares the whole trap
state before every instruction, and its register write and stores: **2,937,207 instructions, no difference beyond those the
specification allows**, which are listed in [the record](verif/results/verification_23da341.txt).

### Certification tests (riscv-arch-test `ff048d2`, Sail 0.17.1)

RTL commit `23da341`, simulation: **305 of 305 pass** (unprivileged 126, privileged 179, of which PMP 72 and interrupts 47).
The first run, on commit `10ecb3a`, passed
296 of 305 and found two defects: `WFI` in U-mode could wait forever, and `mstatus.MXR` and `TVM` were writable although
there is no address translation. Details: [verif/results/verification_23da341.txt](verif/results/verification_23da341.txt).

### Decoding gap of the previous release

Up to RTL commit `179ab18` the unused codes of the MISC-MEM opcode (`funct3` 2 to 7, among them the cache-block instructions such as
`cbo.zero`) were executed as no-ops. They are reserved or belong to extensions this core does not have, and now raise an
illegal-instruction exception, as in Spike. The specification leaves the behaviour of reserved codes open, so this was no
violation, but software that tests for an extension by trying it was misled. `FENCE` and `FENCE.I` still ignore their unused fields.
`sw/directed/undef_miscmem.S` fails on the old RTL and passes on the new one. `sw/directed/undef_system.S` guards the
neighbouring codes of `ECALL`, `EBREAK`, `MRET`, `SRET`, `WFI` and `SFENCE.VMA`, which were already correct.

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

Measured on a Digilent Arty A7-100T at 100 MHz (RTL commit `23da341`), code and data in on-chip block RAM, GCC 14.2.0.

| Benchmark | Per MHz | At 100 MHz |
| :--- | :---: | :---: |
| **CoreMark 1.0**, `rv32im` | **3.659 CoreMark/MHz** | 365.9 CoreMark |
| **Dhrystone 2.1** (1,000,000 runs, no inlining) | **1.725 DMIPS/MHz** | 172.5 DMIPS |

CoreMark ran 5,000 iterations (13.7 s) with the unmodified EEMBC sources. Board output and timing: [fpga/arty_bench/results/](fpga/arty_bench/results/). To reproduce, see [fpga/arty_bench/](fpga/arty_bench/). Scores built with other flags or memory systems are not directly comparable.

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

Core alone, from the 100 MHz implementation of the benchmark design (RTL commit `23da341`, Vivado 2023.2, WNS +0.400 ns):

| LUTs | of these LUTRAM | Registers | Block RAM | DSP |
| :---: | :---: | :---: | :---: | :---: |
| 6,141 | 254 | 2,133 | 0 | 4 |

Report: [fpga/arty_bench/results/](fpga/arty_bench/results/).

---

## 7. Negative Controls

Negative controls confirm that the test harnesses detect bugs and faults rather than passing trivially:

- **Negative Control Verification:** 8 negative control defect gates verified: Timer-IRQ neg, PLIC neg, CLIC neg-level, CLIC neg-en, GPIO neg, PWM neg, WDT neg, SPI neg (all caught with tohost=2).

---

## 8. Reproducibility

`./run_tests.sh` reproduces §2 from this repository. `verif/lockstep/run.sh <first seed> <seeds>`
reproduces the lockstep runs, `verif/spike/run.sh` those against Spike, with `plant` at the end six of the seven planted decoding bugs. `riscv-tests`, the check of every instruction code and the script for the bugs planted in the lockstep runs are not part of this repository. `fpga/arty_bench/sw/build.sh` and `fpga/arty_bench/sim.sh` reproduce §4.
