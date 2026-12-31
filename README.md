<div align="center">

# 5-SIPP-ES

**A 5-stage in-order RV32IMAC microcontroller SoC with M/S/U modes, PMP, vectored preemptive interrupts and a Keccak accelerator, for embedded control on FPGA**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-5--stage%20in--order-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-3.66-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-1.72-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-100%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/5-SIPP-ES/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/5-SIPP-ES/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green" alt="License"/></a>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen" alt="or5.org"/></a>
</p>

</div>

![Block diagram of 5-SIPP-ES: five pipeline stages, privilege modes, interrupt controllers, Keccak unit and peripherals](diagram.svg)

## Overview

5-SIPP-ES is a microcontroller SoC in SystemVerilog. The core issues one instruction per cycle, predicts branches, and runs machine, supervisor and user mode with an 8-entry PMP. The SoC adds 64 KB of instruction and 64 KB of data memory, three interrupt controllers, a Keccak-f[1600] accelerator and the usual peripherals.

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei_Zbb_Zcb` + custom `DOT8` |
| **Pipeline** | 5 stages, in order, single issue (`IF` → `ID` → `EX` → `MEM` → `WB`) |
| **Branch prediction** | 512 two-bit counters with 4 bits of history, 128-entry target buffer, 8-entry return stack |
| **Cryptography** | Keccak-f[1600] accelerator, 24 cycles per permutation |
| **Peripherals** | UART, SPI master, GPIO, PWM/timer, watchdog |
| **Privilege modes** | Machine, Supervisor, User |
| **Memory protection** | 8-entry PMP on fetch, loads, stores and atomics |
| **Interrupts** | CLIC-style controller, PLIC, CLINT |
| **Memory interface** | Synchronous-read instruction and data ports |
| **Debug** | Retirement trace port |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **Bit manipulation and code size:** Zbb and Zcb next to the compressed instruction set
- **`DOT8`:** signed int8×4 dot product, one per cycle
- **Vectored, preemptive interrupts:** handlers are entered through the `mtvt` table, ordered by level
- **Trap delegation:** exceptions and interrupts can be handled in supervisor mode
- **Keccak-f[1600]:** the permutation of SHA-3 and SHAKE, one round per cycle
- **FreeRTOS:** kernel, board support and a preemptive demo are included
- **Plain SystemVerilog** without proprietary IP

## Performance

Measured on a Digilent Arty A7-100T with code and data in block RAM, GCC 14.2.0. Sources and scripts: [fpga/arty_bench/](fpga/arty_bench/).

| Benchmark | Per MHz | At 100 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **3.659 CoreMark/MHz** | 365.9 CoreMark |
| Dhrystone 2.1 | **1.725 DMIPS/MHz** | 172.5 DMIPS |

## FPGA Implementation

The core in the benchmark SoC, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

| Resource | Value |
| :--- | :---: |
| Clock | 100 MHz |
| LUTs | 6,141 |
| Registers | 2,133 |
| DSP blocks | 4 |
| Block RAM | 0 |

## Verification

| Method | Result |
| :--- | :--- |
| RISC-V architecture tests (`riscv-arch-test`) | 305 / 305 |
| Random programs against Spike | 2.9 million instructions, equal within the specification |
| Random programs against an instruction-set model | 3.0 million instructions, 0 mismatches |
| Bounded formal checks (`riscv-formal`) | 95 / 95 |
| SoC, directed and FreeRTOS programs | all pass |

Full report: [tests.md](tests.md)

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| Verilator | 5.x (5.020 and 5.036 used) | Simulation |
| Python | 3.10 or later | Test program generators |
| RISC-V GCC | `riscv-none-elf-gcc` | Directed tests, FreeRTOS, benchmarks |
| Vivado | 2023.2 | FPGA builds |

`RISCV_TC=/path/to/toolchain/bin` selects a toolchain outside `PATH`.

### Build and test

```bash
./build.sh                  # build the simulator, run the 16 SoC programs
./run_directed.sh           # 28 directed assembly tests
./run_rtos.sh               # FreeRTOS demo and its control
./run_tests.sh              # all of the above, compared with tests/expected.txt
verif/lockstep/run.sh 1 20  # random programs: first seed, number of seeds
./build.sh clean            # remove build results
```

## Memory Map and DOT8

| Address | Device | Address | Device |
| :--- | :--- | :--- | :--- |
| `0x0000_0000` | Instruction memory, 64 KB | `0x1200_0000` | PWM / timer |
| `0x0200_0000` | CLINT | `0x1300_0000` | Watchdog |
| `0x0300_0000` | CLIC-style controller | `0x1400_0000` | SPI master |
| `0x0C00_0000` | PLIC | `0x3000_0000` | Keccak-f[1600] |
| `0x1000_0000` | UART | `0x3000_1000` | LFSR |
| `0x1100_0000` | GPIO | `0x8000_0000` | Data memory, 64 KB |

`DOT8 rd, rs1, rs2` (opcode `0001011`, funct3 `000`, funct7 `0000000`) adds the four signed byte products of `rs1` and `rs2`. Details: [design notes](docs/design-notes.md).

## Repository Layout

```
5-SIPP-ES/
├── rtl/core/        pipeline, decoder, ALU, divider, CSRs, PMP
├── rtl/soc/         SoC top, memories, interrupt controllers, peripherals, Keccak
├── tb/              SoC testbench
├── programs/        generators of the SoC test programs
├── sw/directed/     directed assembly tests
├── rtos/            FreeRTOS kernel, board support, demo
├── fpga/            arty_a7: SoC wrapper; arty_bench: benchmark SoC
├── verif/           architecture tests, random programs
├── docs/            design notes
└── tests/           expected results of the regression
```

## Documentation

- [Test report](tests.md)
- [Design notes](docs/design-notes.md): SoC, memory map, `DOT8`, notes for software
- [Verification setup](verif/README.md)
- [Benchmark SoC and scripts](fpga/arty_bench/)

## License

[MIT License](LICENSE)
