# riscv-arch-test (vendored subset)

Upstream: <https://github.com/riscv/riscv-arch-test>, commit `fce1220`.
License: Apache-2.0, see [LICENSE](LICENSE) in this directory.

Only what the Zcb tests need is vendored here, not the 686 MB upstream tree:

- `tests/rv32i/Zcb`, `tests/rv32i/ZcbM`, `tests/rv32i/ZcbZbb` — the 11 test
  bodies.
- `tests/env` — the framework headers those tests include.

`tests/env/sail_macros.h` is deliberately **not** vendored: it replaces the
target's `RVMODEL_*` macros with Sail/HTIF ones for the reference build, and
5-SIPP-ES produces its reference on its own RTL. A shim of the same name in
`tests/arch/five_sipp_es` sits ahead of this directory on the include path.

The target files the framework expects from the device under test —
`rvtest_config.h`, `rvmodel_macros.h`, the linker script and the Zcb
equivalence header — are 5-SIPP-ES's own and live in `tests/arch/five_sipp_es`.
`run_arch_test.sh` at the top of the repository builds and runs the suite.

Nothing in this directory is modified from upstream.
