<p align="center"><a href="https://or5.org"><img src="assets/or5-logo.png" alt="OR5 Labs" width="120"></a></p>

# Vajra

**32-bit microcontroller SoC**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/vajra/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/vajra/actions/workflows/ci.yml)

> **Status: research prototype.** It builds and passes its own self-checking simulations (see [Test status](#test-status)). It has not been through architectural compliance testing, formal verification or silicon, and is not yet production-ready.

## Purpose

The family's complete 32-bit microcontroller SoC: a 5-stage RV32IMAC core with supervisor mode and a full peripheral set. Its Keccak and int8 dot-product blocks are SoC options; the family's dedicated PQC and AI cores are Netra and Prajna.

| | |
|---|---|
| ISA | RV32IMAC + Zicsr, M/S/U privilege |
| Specialty | A self-contained MCU SoC. |
| License | MIT |

## Microarchitecture

- 5-stage in-order pipeline with forwarding and load-use stall.
- Full `medeleg`/`mideleg` delegation with MRET/SRET; 8-entry PMP (TOR/NA4/NAPOT).
- SoC: CLINT, PLIC, CLIC, UART, SPI, GPIO, PWM, Keccak, LFSR entropy block; FPGA wrappers.

## Build and test

Requirements: Icarus Verilog 12, Python 3 (with `numpy` for the FPU vectors), and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline, because most testbenches end with `$finish` and exit 0 even on failure. Some tests include deliberate negative controls, so a baseline can contain expected FAIL lines.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 19 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 17 | 0 | Pass (baseline) |

## Known limitations

- The "TRNG" is a linear-feedback shift register: a deterministic pseudo-random sequence for simulation. It is **not** a true random number generator and must not be used for key generation.
- No riscv-arch-test (RISCOF) results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet.

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
