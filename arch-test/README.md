# riscv-arch-test (v2.7.4) on 5-SIPP-ES

Official RISC-V Architecture Test suite, legacy framework with the upstream
reference signatures in the suite repository. Suites run: rv32i_m
`I`, `M`, `C`, `privilege`, `Zifencei` (90 tests).

    ./build.sh arch          # build the simulator and run all suites
    make arch                # same
    python3 arch-test/run_arch_test.py [--suite I|M|C|privilege|Zifencei] [--test NAME] [-j N]

The suite is fetched on demand (`git clone --branch 2.7.4`) into the ignored
`arch-test/riscv-arch-test`; `riscv-test-suite` and `riscv-test-env` are
symlinks into it. An existing checkout can be linked in by hand:
`ln -s <path-to-riscv-arch-test-2.7.4> arch-test/riscv-arch-test`.

## Harness

- `tb/tb_five_sipp_es_arch.sv` drives `five_sipp_es_core` directly on a flat
  2 MB RAM at 0x0 (reset PC 0x0). The RAM mimics the SoC BRAM timing
  (combinational instruction read, one-cycle data acknowledge). The SoC itself
  is not used because its IRAM is 64 KB and hard-wired, too small for the
  larger branch/jal tests (0.2-1.7 MB).
- A store to 0x2000_0000 (tohost) ends the run; the words between
  `begin_signature` and `end_signature` are written out and compared with the
  upstream `*.reference_output` file, line by line.
- `target/five_sipp_es/` holds `model_test.h`, `link.ld`, `entry.S`.
- Misaligned loads/stores trap in this core, which matches the upstream
  reference signatures, so no override of the references is applied.

## Excluded / not covered

No test of the selected suites is skipped. Not covered because riscv-arch-test
2.7.4 has no such suite: A (atomics), B / Zba / Zbb / Zbs, Zcb. Zcb is checked
by the separate `../run_arch_test.sh` flow, whose reference signatures are
derived from the same sources built with equivalent base instructions
(self-derived, not upstream reference signatures).

## Result

89 of 90 pass. Failing: `Zifencei/Fencei`. The core decodes FENCE.I as a NOP
and does not flush the already-fetched instruction after it, so a store that
rewrites the next instruction is not seen (x2/x3 stay 0 instead of 0x12/0x42).
