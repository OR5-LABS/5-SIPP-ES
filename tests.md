# Test Report: 5-SIPP-ES

Tested RTL: commit `23da341`. Later commits change comments, scripts and documents.

## 1. Summary

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :---: |
| Repository regression | SoC, directed programs, FreeRTOS | 3 scripts, 47 PASS lines | pass | [2](#2-repository-regression) |
| Directed programs | Privilege, PMP, traps, interrupts, CSRs, peripherals | 28 programs | 28 of 28 | [3](#3-directed-tests) |
| RISC-V architecture tests | Behaviour of each extension and of the privileged ISA | 305 programs | 305 of 305 | [4](#4-risc-v-architecture-tests) |
| Random programs against a model | Every retired instruction, store and trap | 2,980,918 instructions | 0 mismatches | [5](#5-random-programs) |
| Random programs against Spike | Trap state, registers and stores at every instruction | 2,937,207 instructions | equal within the specification | [5](#5-random-programs) |
| `riscv-tests` | Upstream instruction and privilege tests | 103 programs | 100 of 103 | [6](#6-upstream-riscv-tests) |
| `riscv-formal` | Bounded checks from reset | 95 checks | 95 of 95 | [7](#7-formal-checks) |
| Special tests | FreeRTOS, Keccak, divider | 3 tests | pass | [8](#8-special-tests) |
| All instruction codes | Decoder: legal or illegal | 2^30 32-bit codes, all 16-bit codes | 0 wrong | [9](#9-all-instruction-codes) |
| Planted bugs | Test bench quality | 7 decoding bugs, 1 pipeline bug | all found | [10](#10-test-bench-quality) |
| Board | CoreMark, Dhrystone at 100 MHz | 2 programs | validated | [11](#11-board) |

| Tool | Version |
| :--- | :--- |
| Verilator | 5.036, regression also with 5.020 |
| GCC | 14.2.0; architecture tests: xPack 15.2.0-1; regression also with 13.2.0 |
| `riscv-arch-test` | `ff048d2`, expected values from Sail 0.17.1 |
| Spike | `7d673bd` |
| `riscv-tests` | `d11abcf` |
| `riscv-formal` | `c992aa6`, OSS CAD Suite 2026-12-26, solver yices |
| Vivado | 2023.2 |

## 2. Repository regression

`./run_tests.sh` runs three scripts and compares exit code and verdict lines with [tests/expected.txt](tests/expected.txt).

| Script | Content | PASS lines | Result |
| :--- | :--- | :---: | :--- |
| `build.sh` | 16 SoC programs and the overall verdict | 17 | pass |
| `run_directed.sh` | 28 directed programs | 28 | pass |
| `run_rtos.sh` | FreeRTOS demo and its control | 2 | pass |

SoC programs of `build.sh`. A control has one function switched off and must report 2 instead of 1.

| Program | What it checks | Expected `tohost` |
| :--- | :--- | :---: |
| smoke | Integer, multiply, branch, memory, CSR, `ECALL`/`MRET`, `DOT8`, LFSR, Keccak | 1 |
| timer IRQ / WFI | `WFI` waits for the timer interrupt; cause and return address | 1 |
| timer IRQ control | Interrupt masked in `mie` | 2 |
| PLIC | Two external sources with different priority, claim and complete | 1 |
| PLIC control | External interrupt masked in `mie` | 2 |
| CLIC | Vectored entry; a higher level preempts a running handler | 1 |
| CLIC level control | A lower level waits for the running handler | 2 |
| CLIC enable control | Source masked in the controller | 2 |
| GPIO | Output, input, set, clear, toggle through a loopback | 1 |
| GPIO control | Direction set to input | 2 |
| PWM | Period match flag, counter restart, write-one-to-clear | 1 |
| PWM control | Timer disabled | 2 |
| Watchdog | Stays quiet while kicked, fires when left alone | 1 |
| Watchdog control | Never kicked | 2 |
| SPI | Two bytes through a loopback | 1 |
| SPI control | SPI disabled | 2 |

## 3. Directed tests

`./run_directed.sh`: each program in `sw/directed/` checks itself and writes 1 to `tohost` on success. 28 of 28 pass.

| Program | What it covers |
| :--- | :--- |
| `amo_misaligned` | LR, SC and AMO on a misaligned address: cause 4 or 6, `mtval`, memory unchanged |
| `clic_csr_once` | A CSR instruction interrupted by the CLIC-style controller takes effect once |
| `clic_mie` | Its interrupts wait in M-mode while `mstatus.MIE` = 0 |
| `counters_u` | `cycle` and `instret` below M-mode follow `mcounteren` and `scounteren` |
| `csr_illegal` | An access to an unknown CSR is an illegal instruction |
| `csr_warl` | Reserved fields of `mstatus`, `pmpcfg`, `medeleg` and others read back 0 |
| `ecall_after_load` | A trap behind a waiting load is taken once, with the right cause and `MPP` |
| `irq_during_wait` | An interrupt that arrives while a load waits reaches the handler |
| `irq_idle_loop` | An interrupt in a loop of a single jump |
| `irq_mode` | Global enables when the interrupt goes to a more privileged mode |
| `irq_priority` | Order MEI, MSI, MTI, SEI, SSI, STI |
| `keccak_full` | All 25 lanes of Keccak-f[1600] of the zero state |
| `load_amo` | A load directly followed by an AMO keeps its result |
| `mcycle_write` | `mcycle` and `mcycleh` are writable, carry between them |
| `minstret_read` | The instruction that reads `minstret` is counted |
| `mip_seip` | `mip.SEIP` written by M-mode raises a supervisor interrupt |
| `mpp_warl` | `mstatus.MPP` never holds the reserved mode |
| `mprv` | M-mode loads and stores with the privilege in `MPP` |
| `pmp_fetch`, `pmp_fetch_span` | Execute permission, also for an instruction over two words |
| `pmp_napot` | A NAPOT region covers its whole size |
| `pmp_tor_lock` | A locked TOR entry locks its lower bound |
| `s_delegation` | Delegated exception and interrupt, `SRET` |
| `uart_baud` | The 16-bit baud divisor reads back |
| `undef_miscmem` | Reserved MISC-MEM codes trap; `FENCE` and `FENCE.I` ignore unused fields |
| `undef_system` | Codes next to `ECALL`, `EBREAK`, `MRET`, `SRET`, `WFI`, `SFENCE.VMA` trap in M, S and U mode |
| `wdt_reset` | The watchdog resets the SoC; data memory keeps its contents |
| `wfi_umode` | `WFI` in U-mode is illegal; in S-mode `mstatus.TW` decides |

## 4. RISC-V architecture tests

`riscv-arch-test` `ff048d2`, self-checking programs with expected values from the Sail model 0.17.1. Declared configuration: RV32IMAC, Zbb, Zcb, Zicsr, Zifencei, Zicntr with `cycle` and `instret`, M/S/U modes, Svbare, 8 PMP entries.

| Unprivileged | Passed | Privileged | Passed |
| :--- | :---: | :--- | :---: |
| I | 39 / 39 | Exceptions | 9 / 9 |
| M | 8 / 8 | Interrupts | 47 / 47 |
| Zmmul | 4 / 4 | PMP | 72 / 72 |
| Zaamo | 9 / 9 | S | 9 / 9 |
| Zalrsc | 2 / 2 | Sm | 29 / 29 |
| Zbb | 18 / 18 | Sv | 1 / 1 |
| Zca | 26 / 26 | Svbare | 3 / 3 |
| Zcb | 11 / 11 | U | 9 / 9 |
| Zicntr | 2 / 2 | | |
| Zicsr | 6 / 6 | | |
| Zifencei | 1 / 1 | | |
| **Sum** | **126 / 126** | **Sum** | **179 / 179** |

**Total: 305 of 305.**

## 5. Random programs

### Against an instruction-set model

[verif/lockstep](verif/lockstep/run.sh) generates programs, runs them on the RTL and on a separately written model in C++, and compares every retired instruction (PC, register, value), every store and every trap (PC, cause, `tval`).

Varied: RV32IMAC, Zbb, Zcb and `DOT8`, code at halfword addresses, self-modifying code with `FENCE.I`, illegal codes and codes one field away from a defined one, M/S/U modes, delegation, `MPRV`, `TW`/`TSR`, PMP regions on code and data (locked ones too), timer, software, external and CLIC-style interrupts, `WFI`, data wait states.

| Seeds | Instructions | In S and U mode | Cycles | Traps | Interrupts | From the CLIC-style controller | Mismatches |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | :---: |
| 1 - 75 | 750,000 | 317,495 | 1,750,363 | 62,427 | 28,321 | 4,868 | 0 |
| 76 - 150 | 740,779 | 305,739 | 1,680,548 | 56,883 | 26,849 | 4,749 | 0 |
| 151 - 225 | 746,744 | 352,154 | 1,918,013 | 111,158 | 30,994 | 4,375 | 0 |
| 226 - 300 | 743,395 | 316,721 | 1,736,242 | 66,453 | 27,748 | 4,689 | 0 |
| **Total** | **2,980,918** | **1,292,109** | **7,085,166** | **296,921** | **113,912** | **18,681** | **0** |

Each seed runs up to 10,000 instructions. Seeds 126, 156 and 237 end early in a trap loop on which core and model agree.

### Against Spike

[verif/spike](verif/spike/run.sh) links Spike `7d673bd` as a library. Before every instruction it compares privilege, the trap CSRs and the PMP registers, after it the register write and the stores, and at the end the whole memory. Varied: M, S and U mode, delegation, PMP, `MPRV`, interrupts, `WFI`, data wait states, illegal codes.

| Seeds | Instructions | Below M-mode | Traps | Interrupts | Cycles |
| :--- | ---: | ---: | ---: | ---: | ---: |
| 1 - 100 | 965,262 | 293,357 | 64,021 | 57,687 | 1,872,525 |
| 101 - 200 | 991,160 | 266,766 | 44,637 | 54,887 | 1,844,605 |
| 201 - 300 | 980,785 | 312,119 | 48,663 | 56,670 | 1,843,554 |
| **Total** | **2,937,207** | **872,242** | **157,321** | **169,244** | **5,560,684** |

Every difference is one that the specification leaves to the implementation:

| Difference | Count |
| :--- | ---: |
| `medeleg` is WARL: bits of exceptions that occur in M-mode only read 0 | 1,587 |
| SC fails after another store, atomic, trap or return since LR (spurious failure allowed) | 389 |
| `mstatus.MPP` after reset | 300 |
| `mcycle` counts clock cycles | 59 |
| `marchid`, `mimpid` | 32 |
| `mcounteren`, `scounteren` are WARL: bits CY and IR | 24 |
| `mip` shows the interrupt lines | 2 |

## 6. Upstream riscv-tests

`riscv-tests` `d11abcf`: 100 of 103 pass.

| Group | Passed | Group | Passed |
| :--- | :---: | :--- | :---: |
| `rv32ui` | 42 / 43 | `rv32uzbb` | 18 / 18 |
| `rv32um` | 8 / 8 | `rv32uzcb` | 1 / 1 |
| `rv32ua` | 10 / 10 | `rv32mi` | 15 / 16 |
| `rv32uc` | 1 / 1 | `rv32si` | 5 / 6 |

| Program | Reason |
| :--- | :--- |
| `rv32ui/ma_data` | Expects misaligned loads and stores to complete; this core raises an address-misaligned exception |
| `rv32si/dirty` | Uses virtual memory; `satp` is read-only zero in this core |
| `rv32mi/illegal` | Expects `SFENCE.VMA` to trap; here it is a no-op, which the specification allows as well |

## 7. Formal checks

`riscv-formal` `c992aa6`, solver yices. A check passes when no program and no memory content leads to a violation within the given number of cycles from reset.

| Checks | Number | Cycles | Result |
| :--- | :---: | :---: | :---: |
| Consistency: `causal`, `cover`, `ill`, `pc_bwd`, `pc_fwd`, `reg`, `unique` | 7 | 14 | 7 / 7 |
| RV32IMC instructions | 70 | 12 | 70 / 70 |
| Zbb instructions | 18 | 12 | 18 / 18 |

Settings: multiply and divide use the alternative operations of `riscv-formal`; the CLIC-style interrupt input is idle; software writes neither `mseccfg` nor `tdata1`; data memory answers in one cycle; an access fault of the checked instruction itself is left to the PMP tests in sections 3 to 5. The harness is `verif/formal/cores/fcore_es5.sv` in the 5-SIPP-ESR repository.

## 8. Special tests

| Test | Method | Result |
| :--- | :--- | :--- |
| FreeRTOS | Producer and consumer of equal priority exchange 12 values through a queue; a supervisor checks count and sum | pass |
| FreeRTOS without the timer tick | The same program must stall | stalls |
| Keccak-f[1600] | All 25 lanes of the permutation of the zero state (`keccak_full`) | pass |
| Divider unit | 8,000,400 divides and remainders compared with C arithmetic (unit unchanged since `972d402`) | 0 wrong |

## 9. All instruction codes

Every code went through the decode logic of the core; the answer "legal or illegal" was compared with the ratified instructions of its extensions (`riscv-opcodes`).

| Codes | Modes | Executed without a definition | Defined, but trapped |
| :--- | :--- | :---: | :---: |
| All 2^30 32-bit codes | M | 0 | 0 |
| SYSTEM opcode, 2^25 codes | S and U, with `TW`, `TVM`, `TSR` all 0 and all 1 | 0 | 0 |
| All 16-bit codes | M, S, U | 0 | 0 |

The custom-0 opcode executes `DOT8` and traps on every other code.

## 10. Test bench quality

One bug at a time was planted in a copy of the RTL. The entry is the first place where it was found.

| Planted bug | Model | Spike |
| :--- | :--- | :--- |
| MISC-MEM codes with funct3 2 to 7 run as no-ops | seed 1, instruction 235 | seed 9, instruction 739 |
| The same, funct3 2 and 3 | seed 7, instruction 105 | seed 9, instruction 3,423 |
| `FENCE` and `FENCE.I` with non-zero `rd` trap | seed 8, instruction 929 | seed 28, instruction 678 |
| `ECALL`, `EBREAK`, `MRET`, `SRET`, `WFI` with non-zero `rd` or `rs1` run | seed 3, instruction 216 | seed 4, instruction 108 |
| The same, `rd` | seed 11, instruction 1,639 | seed 4, instruction 108 |
| The same, `rs1` | seed 8, instruction 1,705 | seed 15, instruction 1,499 |
| `SFENCE.VMA` with non-zero `rs1` traps | seed 7, instruction 686 | - |
| Load-use hazard ignored | formal check `reg` fails, as it must | - |
| Two interrupt priorities swapped (on commit `179ab18`) | found | - |

Controls: the 8 control programs in section 2 and the FreeRTOS run without tick in section 8.

## 11. Board

Digilent Arty A7-100T, RTL `23da341` at 100 MHz, code and data in block RAM, GCC 14.2.0. The board prints its own result over the UART.

| Program | Run | Clock ticks | Time | Score | Self-check |
| :--- | :--- | ---: | ---: | :--- | :--- |
| CoreMark 1.0, `rv32im` | 5,000 iterations | 1,366,586,932 | 13.7 s | **3.659 CoreMark/MHz**, 365.9 CoreMark | all CRCs right |
| Dhrystone 2.1 | 1,000,000 runs | 330,000,069 | 3.3 s | **1.725 DMIPS/MHz**, 172.5 DMIPS | all values right |

Flags: CoreMark (unmodified EEMBC sources) `-O3 -funroll-all-loops -finline-limit=10000 --param max-inline-insns-auto=200 -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`; Dhrystone `-O3 -fno-inline -mbranch-cost=1 -fno-code-hoisting -fno-if-conversion2`. Scores are computed from the ticks and rounded.

The same SoC in simulation:

| Program | Architecture | Clock ticks | Score |
| :--- | :--- | ---: | :--- |
| CoreMark, 10 iterations | `rv32im_zicsr` | 2,732,916 | 3.659 CoreMark/MHz |
| CoreMark, 10 iterations | `rv32imc_zicsr` | 2,844,600 | 3.515 CoreMark/MHz |
| Dhrystone, 20,000 runs | `rv32im_zicsr` | 6,600,075 | 1.725 DMIPS/MHz |

Earlier versions: commit `bd99d6e` at 85 MHz, 3.662 CoreMark/MHz and 1.679 DMIPS/MHz; the first core with falling-edge memories at 40 MHz, 3.755 CoreMark/MHz and 1.683 DMIPS/MHz.

### Instruction timing

Design values, taken from the RTL.

| Instruction | Cycles | Mechanism |
| :--- | :---: | :--- |
| ALU, shifts, `LUI`, `AUIPC`, CSR | 1 | Forwarding from EX/MEM and MEM/WB |
| Load, store | 1 | One bubble if the next instruction uses the loaded value |
| Load, store under an active PMP | 3 | S/U-mode, `MPRV`, or a locked entry |
| `MUL*`, `DOT8`, `CLZ`, `CTZ`, `CPOP` | 1 | One bubble if the next instruction uses the result |
| `DIV*`, `REM*` | 3 - 20 | Two quotient bits per cycle after alignment |
| AMO | 3 | Read, modify, write in MEM |
| Predicted branch, jump, return | 1 | Target buffer, counters, return stack |
| Jump, return or taken branch found in ID | 2 | Redirect from ID |
| Misprediction, trap, `xRET`, `FENCE.I`, PMP CSR write | 4 | Registered redirect from EX |

## 12. FPGA implementation

Benchmark SoC on `xc7a100tcsg324-1`, Vivado 2023.2, 100 MHz: setup slack +0.400 ns, hold slack +0.040 ns.

| Part | LUTs | Registers | Block RAM | DSP |
| :--- | ---: | ---: | :---: | :---: |
| Whole design | 6,198 | 2,268 | 24 | 4 |
| **Core** | **6,141** | **2,133** | **0** | **4** |
| - pipeline, predictor, ALU, multiplier | 2,450 | 1,118 | 0 | 4 |
| - CSR file with the PMP lookup | 2,963 | 811 | 0 | 0 |
| - divider | 632 | 204 | 0 | 0 |
| - register file | 110 | 0 | 0 | 0 |

254 of the LUTs of the core are used as memory. A LUT shared by two parts counts in both.

## 13. Tool versions of the regression

| Round | Verilator | GCC | Result |
| :--- | :--- | :--- | :--- |
| Main | 5.036 | 14.2.0 | 3 of 3 scripts |
| Versions of the GitHub workflow | 5.020 | 13.2.0 | 3 of 3 scripts |

## 14. Errors found and fixed

| Error | Shown by | Fixed in |
| :--- | :--- | :--- |
| A load directly followed by an AMO received the AMO's memory value | `load_amo` | `71693d6` |
| An interrupt during a waiting load was lost | `irq_during_wait` | `71693d6` |
| A trap behind a waiting load was taken twice | `ecall_after_load` | `71693d6` |
| A CSR instruction interrupted by the CLIC-style controller ran twice | `clic_csr_once` | `71693d6` |
| Its interrupts ignored `mstatus.MIE` in M-mode | `clic_mie` | `71693d6` |
| Instruction fetch bypassed the PMP | `pmp_fetch`, `pmp_fetch_span` | `71693d6` |
| NAPOT regions covered the lower half of their size | `pmp_napot` | `71693d6` |
| The lower bound of a locked TOR region could be changed | `pmp_tor_lock` | `71693d6` |
| `MPRV` had no effect; `MPP` accepted the reserved mode | `mprv`, `mpp_warl` | `71693d6` |
| Accesses to unknown CSRs did not trap | `csr_illegal` | `71693d6` |
| An instruction reading `minstret` was not counted | `minstret_read` | `71693d6` |
| The low byte of the baud divisor could not be written | `uart_baud` | `71693d6` |
| The watchdog's reset request had no effect | `wdt_reset` | `71693d6` |
| `mip.SEIP` could not be written by M-mode | `mip_seip`, `irq_priority` | `bd99d6e` |
| `pmpcfg`, `medeleg` and the event counters kept reserved values | `csr_warl` | `bd99d6e` |
| `WFI` in U-mode could wait forever; `mstatus.MXR` and `TVM` were writable | architecture tests, 296 of 305 on `10ecb3a` | `179ab18` |
| Reserved MISC-MEM codes ran as no-ops | check of all instruction codes, `undef_miscmem` | `23da341` |

## 15. Reproducing the results

```bash
./run_tests.sh                                       # sections 2 and 3
verif/lockstep/run.sh 1 300 10000                    # section 5, model
verif/spike/run.sh <spike source> <spike build> <work dir> 1 300 10000        # section 5, Spike
verif/spike/run.sh <spike source> <spike build> <work dir> 1 300 10000 plant  # section 10, Spike

fpga/arty_bench/sw/build.sh coremark -f 100 -o cm.mem                         # section 11
vivado -mode batch -source fpga/arty_bench/scripts/build.tcl -tclargs cm.mem 100 out
fpga/arty_bench/board.sh out/core.bit coremark.txt coremark
```

The architecture tests are described in [verif/README.md](verif/README.md).
