# Benchmark Reports

Detailed results from running CoreMark and Dhrystone 2.1 on the **5-SIPP-ES** (formerly *5-SIPP-ES*) SoC core. Measurements are taken in Verilator simulation at a 50 MHz equivalent clock.

Cycle counts are extracted directly from the benchmark output printed over the UART console. Per-second and per-MHz figures are derived from those cycle counts.

---

## Reproducing the Results

Build the Verilator simulator first (only needed once):

```bash
make          # or: ./build.sh
```

Then run the benchmarks:

```bash
cd coremark  && ./run_coremark.sh
cd dhrystone && ./run_dhrystone.sh
```

---

## CoreMark

CoreMark is an industry-standard benchmark designed to stress integer computation — it exercises list processing, matrix operations, and finite-state machine transitions without touching floating point. The score is normalized to clock frequency so cores can be compared regardless of how fast they are clocked.

The port uses the bare-metal `barebones` configuration, compiled at `-O2` with the `riscv64-unknown-elf-gcc` multilib toolchain (`-march=rv32imac_zicsr -mabi=ilp32`).

| Metric | Simulation (50 MHz eq.) |
| :--- | :---: |
| Iterations run | 10 |
| Total execution cycles | 4,937,889 |
| Cycles per iteration | 493,788 |
| Iterations / sec (at 50 MHz) | 101.2 |
| **CoreMark / MHz** | **2.02** |

### Compiler flags

```text
-O2 -march=rv32imac_zicsr -mabi=ilp32 -nostartfiles -nostdlib -fno-builtin-memset -fno-builtin-memcpy -fno-pic -Wl,--no-relax
```

---

## Dhrystone 2.1

Dhrystone is a synthetic workload that focuses on integer and string operations and has historically been used as a proxy for general-purpose CPU performance. The DMIPS score is derived by dividing the Dhrystones/sec figure by 1757 (the VAX 11/780 reference), which gives DMIPS, then normalized to clock frequency.

The port runs 1,000 iterations to measure steady-state execution.

| Metric | Simulation (50 MHz eq.) |
| :--- | :---: |
| Iterations run | 1,000 |
| Total execution cycles | 636,222 |
| Cycles per iteration | 636 |
| Dhrystones / sec (at 50 MHz) | 78,591 |
| DMIPS (at 50 MHz) | 44.73 |
| **DMIPS / MHz** | **0.95** |

### Compiler flags

```text
-O2 -march=rv32imac_zicsr -mabi=ilp32 -nostartfiles -nostdlib -fno-builtin-memset -fno-builtin-memcpy -fno-pic -Wl,--no-relax
```
