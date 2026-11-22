# Test Results

Full pass/fail results for all verification suites on **5-SIPP-ES** (formerly *5-SIPP-ES*, RV32IMAC Microcontroller SoC). Recorded against **Verilator 5.020** and **RISC-V GCC 13.2**. The regression output is captured in `tests/expected.txt` and verified by `./run_tests.sh`.

---

## Simulation & SoC Gate Verification

Run with `make sim` or `./build.sh`.

| Test | Program | What it checks | Expected `tohost` | Result |
| :--- | :--- | :--- | :---: | :---: |
| `smoke` | `build_smoke.py` | Core pipeline, ALU, branch, memory, Keccak accelerator, TRNG | 1 | **PASS** |
| `timer-IRQ/WFI` | `build_irq.py pos` | CLINT timer interrupt delivery & WFI unblocking | 1 | **PASS** |
| `timer-IRQ neg-gate` | `build_irq.py neg` | Negative control: timer interrupt disabled must not trap | 2 | **PASS (gated)** |
| `PLIC ext-IRQ` | `build_plic.py pos` | PLIC external interrupt assertion, claim, and completion | 1 | **PASS** |
| `PLIC neg-gate` | `build_plic.py neg` | Negative control: PLIC disabled source must not trap | 2 | **PASS (gated)** |
| `CLIC vec+preempt` | `build_clic.py pos` | Hardware-vectored dispatch via `mtvt` + preemption | 1 | **PASS** |
| `CLIC neg level-gate`| `build_clic.py nopre` | Lower-level ISR must not preempt higher-level handler | 2 | **PASS (gated)** |
| `CLIC neg en-gate` | `build_clic.py noen` | Unset `clicintie` prevents dispatch | 2 | **PASS (gated)** |
| `GPIO out/in/set/clr`| `build_gpio.py pos` | Loopback out-to-in, atomic SET/CLR/TGL operations | 1 | **PASS** |
| `GPIO neg dir-gate` | `build_gpio.py neg` | Negative control: DIR=0 prevents output driving | 2 | **PASS (gated)** |
| `PWM timer periodic`| `build_pwm.py pos` | Prescaler + period match & interrupt generation | 1 | **PASS** |
| `PWM neg en-gate` | `build_pwm.py neg` | Negative control: enable=0 keeps counter idle | 2 | **PASS (gated)** |
| `WDT kick/timeout` | `build_wdt.py pos` | Watchdog serviced in time stays quiet | 1 | **PASS** |
| `WDT neg fires` | `build_wdt.py neg` | Unserviced watchdog triggers reset/trap | 2 | **PASS (gated)** |
| `SPI loopback byte` | `build_spi.py pos` | SPI master MOSI-to-MISO loopback byte exchange | 1 | **PASS** |
| `SPI neg en-gate` | `build_spi.py neg` | Negative control: disabled SPI initiates no transfer | 2 | **PASS (gated)** |
| **Total Gate Tests**| | | | **17/17 PASS** |

---

## Official RISC-V ISA Suites (`riscv-tests`)

Run with `make isa` (`./run_isa.sh`) and `make rvc` (`./run_isa_rvc.sh`).

| Suite | Instructions Tested | Standard Run (`rv32ima`) | Compressed Run (`rv32imac_zcb`) |
| :--- | :--- | :---: | :---: |
| **`rv32ui`** | Base integer arithmetic, branches, jumps, memory | 41/41 PASS (1 skipped*) | 41/41 PASS (1 skipped*) |
| **`rv32um`** | Hardware multiply and divide (`mul*`, `div*`, `rem*`) | 8/8 PASS | 8/8 PASS |
| **`rv32ua`** | Atomic memory operations (`lr.w`, `sc.w`, `amo*.w`) | 10/10 PASS | 10/10 PASS |
| **`rv32uc`** | 16-bit compressed instruction encodings | 1/1 PASS | 1/1 PASS |
| **`rv32uzbb`** | Bitmanip Zbb (`clz`, `ctz`, `cpop`, `max`, `min`, `rev8`, etc.) | 18/18 PASS | 18/18 PASS |
| **`rv32mi`** | Machine-mode privilege, traps, CSRs, PMP, unaligned | 16/16 PASS | 16/16 PASS |
| **`rv32si`** | Supervisor-mode privilege, `sret`, `wfi`, delegation | 5/5 PASS (1 skipped*) | 5/5 PASS (1 skipped*) |
| **Total** | | **99/99 PASS** | **99/99 PASS** |

*\*Skipped tests: `rv32ui/ma_data` (5-SIPP-ES raises address-misaligned exceptions as permitted; tested via `rv32mi`), `rv32si/dirty` (requires Sv32 paging MMU; 5-SIPP-ES is microcontroller class without MMU).*

---

## Directed RVC / Zcb Tests (`tests/isa/rvc_directed`)

Run with `./run_rvc_directed.sh`.

| Test | What it checks | Result |
| :--- | :--- | :---: |
| `straddle` | 32-bit instructions straddling word boundaries across jumps, branches, load-use stalls | **PASS** |
| `cjump` | Forward/backward `c.j`, `c.beqz`, `c.bnez`, link register updates (`c.jal`, `c.jalr`) | **PASS** |
| `ctrap` | Traps on compressed and straddling instructions (`mcause`, `mepc`, `mtval`) | **PASS** |
| `zcb` | Upper-halfword execution of Zcb instructions and rejection of illegal encodings | **PASS** |

---

## Architectural Compliance (`riscv-arch-test` Zcb Suite)

Run with `make arch` (`./run_arch_test.sh`).

| Suite | Tests | Description | Result |
| :--- | :---: | :--- | :---: |
| `Zcb` | 7 | `c.lbu`, `c.lh`, `c.lhu`, `c.not`, `c.sb`, `c.sh`, `c.zext.b` | **7/7 PASS** |
| `ZcbM` | 1 | `c.mul` (16-bit compressed multiply) | **1/1 PASS** |
| `ZcbZbb` | 3 | `c.sext.b`, `c.sext.h`, `c.zext.h` (compressed sign/zero extension) | **3/3 PASS** |
| **Total** | **11** | | **11/11 PASS** |

---

## Summary of All Regression Suites

| Suite Category | Executable | Test Count | Pass Rate |
| :--- | :--- | :---: | :---: |
| Self-Checking SoC Gate | `build.sh` | 17 | **100%** |
| Official riscv-tests (Standard) | `run_isa.sh` | 99 | **100%** |
| Official riscv-tests (Compressed Stress) | `run_isa_rvc.sh` | 99 | **100%** |
| Directed RVC/Zcb Edge Cases | `run_rvc_directed.sh` | 4 | **100%** |
| Official riscv-arch-test Zcb | `run_arch_test.sh` | 11 | **100%** |
| **All Test Suites Combined** | `run_tests.sh` | **230** | **100% PASS** |
