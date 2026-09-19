# Vajra

**32-bit microcontroller SoC**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/vajra/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/vajra/actions/workflows/ci.yml)

> **Status: research prototype.** It passes its own self-checking SoC simulations and 80 of the 81 official riscv-tests it runs; 2 more are skipped with a stated reason (see [Test status](#test-status)). The one failure is RV32C, which is not implemented. It has not been through riscv-arch-test (RISCOF), formal verification or silicon, and is not production-ready.

## Purpose

The family's complete 32-bit microcontroller SoC: a 5-stage RV32IMA core with supervisor mode and a full peripheral set. Its Keccak and int8 dot-product blocks are SoC options; the family's dedicated PQC and AI cores are Netra and Prajna.

| | |
|---|---|
| ISA | RV32IMA + Zicsr, M/S/U privilege (RV32C is not implemented yet; `misa.C` = 0) |
| Specialty | A self-contained MCU SoC. |
| License | MIT |

## Microarchitecture

- 5-stage in-order pipeline with forwarding and load-use stall.
- A extension: LR.W/SC.W with a single reservation, and AMOs as a read-then-write sequence in the MEM stage.
- Full `medeleg`/`mideleg` delegation with MRET/SRET; `mstatus` TVM/TSR/TW; 8-entry PMP (TOR/NA4/NAPOT).
- SoC: CLINT, PLIC, CLIC, UART, SPI, GPIO, PWM, Keccak, LFSR entropy block; FPGA wrappers.

## Build and test

Requirements: Icarus Verilog 12, Python 3, and a RISC-V GCC (for `run_isa.sh`). Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
./build.sh                 # SoC self-checking gate only (16 programs)
./run_isa.sh [suite ...]   # official riscv-tests only, for example ./run_isa.sh rv32ui
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Each script also sets its own exit code. `build.sh` exits 1 if any program misses its expected `tohost` value, never reaches `tohost` (timeout or halt), or trips a protocol assertion in `rtl/core/vajra_assertions.sv`. `run_isa.sh` exits 1 if any test fails to build or fails. Eight `build.sh` programs are deliberate negative controls whose correct outcome is the FAIL sentinel (`tohost` = 2); the script passes only when they produce it. `make sim` and `build.ps1` (Windows) run the smoke program and exit non-zero unless the testbench prints its PASS line with no assertion errors.

`run_isa.sh` builds the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) sources vendored in `third_party/riscv-tests` (BSD license in that directory) with a Vajra version of the `p` test environment: code and data are linked at 0x0 in IRAM, and `tohost` is the SoC register at 0x2000_0000. Each test runs on the unmodified SoC and testbench (`tb/tb_vajra.sv`) with a 200,000-cycle budget.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 20 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 17 | 0 | Pass: 16/16 gate programs, including 8 negative controls |
| `run_isa.sh` | 1 | 80 | 2 | Known failure: `rv32uc/rvc` (RV32C not implemented) |

### Official ISA tests (`run_isa.sh`)

| Suite | Pass | Fail | Skipped |
|---|---|---|---|
| rv32ui | 41 | 0 | 1 (`ma_data`) |
| rv32um | 8 | 0 | 0 |
| rv32ua | 10 | 0 | 0 |
| rv32uc | 0 | 1 (`rvc`) | 0 |
| rv32mi | 16 | 0 | 0 |
| rv32si | 5 | 0 | 1 (`dirty`) |
| **Total** | **80** | **1** | **2** |

Skipped tests, with the reason the script prints:

- `rv32ui/ma_data` needs misaligned loads and stores in hardware. Vajra raises address-misaligned exceptions instead, which the privileged specification permits; `rv32mi/ma_addr` and the four `rv32mi/*-misaligned` tests check that behavior and pass.
- `rv32si/dirty` needs Sv32 virtual memory. Vajra has no MMU, and `satp` reads as zero.

Some passing tests take the path for an absent optional feature: `rv32mi/breakpoint` finds no trigger module, `rv32mi/pmpaddr` finds a PMP granularity of 4 bytes (G = 0), and `rv32mi/ma_fetch` finds that `misa.C` cannot be set.

The official tests found these RTL bugs, which are now fixed. Each listed test failed before its fix and passes after it.

| Bug | Tests that caught it |
|---|---|
| The PMP unit saw an all-X configuration in simulation (the CSR file drove it through an unpacked-array output port, which Icarus 12 does not propagate), so every S/U-mode load and store took an access fault. | rv32ui `lb` `lbu` `lh` `lhu` `lw` and other U-mode memory tests |
| A taken JAL/JALR was flushed from EX/MEM by its own redirect, which dropped the link-register write. | rv32ui `jal` `jalr` `auipc` `fence_i` |
| The BRAM acknowledge meant "an access happened last cycle", so a load or store directly behind another one completed at once with stale data. | rv32ui `sb` `sh` `sw` `st_ld` |
| The load-use bubble flushed ID/EX during a memory stall, destroying the load in EX. | rv32ui `ld_st` |
| The A extension was not implemented: AMOs asserted read and write together without computing a result, SC.W had no reservation and returned the address, and AMO addresses were rs1 + rs2. | all 10 rv32ua tests |
| CSRRWI/CSRRSI/CSRRCI used the value of register x[uimm] instead of the immediate, and CSR privilege and read-only checks were missing. | rv32mi `csr`, rv32si `csr` |
| `mip`/`sip` SSIP and STIP were not writable, M-level supervisor interrupts had no cause code, WFI did not wake on a pending and enabled interrupt, and `mstatus` TVM/TSR/TW were missing. | rv32mi `illegal`, rv32si `wfi` |
| `minstret` counted only instructions that write a register, and an explicit write did not suppress the writing instruction's own increment. | rv32mi `instret_overflow` |
| A jump or taken branch to an address with bit 1 set fetched the enclosing aligned word instead of trapping, while `misa` claimed C. | rv32mi `ma_fetch`, rv32si `ma_fetch` |

## Known limitations

- **RV32C is not implemented.** Fetch is 32-bit aligned and always advances by 4, and `rtl/core/vajra_compress.sv` is not connected to the pipeline. Code review also found encoding errors in that expander (for example the C.J/C.JAL offset bit order and the C.BEQZ/C.LWSP immediate widths). `misa.C` reads 0, and `rv32uc/rvc` fails. Adding C needs a realigning fetch unit, a corrected expander and PC+2 link values.
- Unimplemented CSR addresses read as 0 and ignore writes instead of raising an illegal-instruction exception. This includes the user counters `cycle`, `time` and `instret` (0xC00 to 0xC82) and `mcounteren`/`scounteren`.
- `minstret` counts an instruction when it leaves EX and takes the count back if the instruction then faults in MEM.
- PMP checks apply to data accesses only; instruction fetches are not checked.
- CI does not run `build.ps1`, `make sim` or the FPGA builds. The FPGA `.f` file lists in `fpga/` omit the CLIC, GPIO, PWM, WDT and SPI sources and reference a `common/rtl` directory that is not in this repository.
- The "TRNG" is a linear-feedback shift register: a deterministic pseudo-random sequence for simulation. It is **not** a true random number generator and must not be used for key generation.
- No riscv-arch-test (RISCOF) results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet.

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
