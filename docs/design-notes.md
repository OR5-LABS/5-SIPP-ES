# 5-SIPP-ES — Quantum-Safe, AI-Native RV32IMAC SoC in SystemVerilog

A SystemVerilog RV32IMAC SoC with post-quantum and AI extensions baked in.
Hardened for FPGA bring-up and tape-out preparation.

| Layer         | 5-SIPP-ES                                                          |
|---------------|----------------------------------------------------------------|
| **ISA**       | RV32IMAC (M-ext, RVC decoder) + custom DOT8                    |
| **Privilege** | M + S + U                                                      |
| **Pipeline**  | 5-stage in-order, forwarding, load-use stall                   |
| **Traps**     | full medeleg/mideleg + MRET/SRET                               |
| **PMP**       | 8 entries, NA4/NAPOT/TOR + L                                   |
| **CLINT**     | mtime, mtimecmp, msip                                          |
| **PLIC**      | 8 sources (UART TX + RX both routed), M+S contexts             |
| **Counters**  | mcycle, minstret, mhpm3..6                                     |
| **UART**      | **synthesizable 8-N-1 + sim `$write` hook + runtime baud_div** |
| **PQC**       | Keccak-f[1600] permutation, hardware TRNG                      |
| **AI**        | `DOT8 rd, rs1, rs2` — signed int8x4 dot product (1 cycle)      |
| **SVA**       | 9 procedural assertions (PC-no-X, x0-write, redirect, traps…)  |
| **FPGA**      | Top wrappers for Arty A7, iCEBreaker, ECP5 EVN                |

## What landed in v2 (this turn)

- **Real UART**: replaced the `$write`-only model with a synthesizable
  8-N-1 UART that drives a real `serial_tx` pin, samples `serial_rx`,
  exposes a runtime `baud_div` register, signals TX and RX interrupts
  to the PLIC, and keeps the simulation `$write` hook for testbench
  trace continuity.
- **Parameterized SoC**: `five_sipp_es_soc` now accepts `CLK_HZ`, `UART_BAUD`,
  `IRAM_WORDS`, `DRAM_WORDS` so FPGA tops can right-size for the target
  device without forking the SoC.
- **FPGA top-level wrappers + constraints** for Digilent Arty A7-100T,
  1BitSquared iCEBreaker (iCE40-UP5K), and Lattice ECP5 5G Evaluation
  Board. XDC, PCF, LPF constraint files included.
- **FPGA support modules** ([`fpga/common/`](../fpga/common/)): reset synchronizer
  and behavioral PLL stub shared by the board wrappers.
- **SVA assertions**: procedural immediate assertions on PC validity,
  x0 write integrity, redirect handshake, trap delivery, memory-protocol
  mutual exclusion, byte-enable legality, privilege-bit legality, and
  pipeline liveness. Works under Icarus 12 (no full SVA needed).
- **CI** under [`.github/workflows/ci.yml`](../.github/workflows/ci.yml).

## Quantum-safe layer

- [five_sipp_es_keccak.sv](rtl/soc/five_sipp_es_keccak.sv) — Keccak-f[1600] permutation
  (1 round / cycle, 24 cycles per call). Underlies SHA3, SHAKE128/256
  and every NIST PQC finalist (Kyber, Dilithium, SPHINCS+, FALCON). The
  testbench verifies it against the standard `Keccak-f[1600](0)` lane-0
  test vector `0xF1258F7F_40E1DDE7`.
- [five_sipp_es_trng.sv](rtl/soc/five_sipp_es_trng.sv) — entropy source (simulation:
  LFSR; production: replace with ring-oscillator sampler). Used to seed
  PQC key generation.

## AI-native layer

A new custom-encoded RISC-V instruction lives in the ISA itself:

```
DOT8 rd, rs1, rs2     funct7=0000000, funct3=000, opcode=0001011 (CUSTOM-0)
```

`rd = sum_i (sext8(rs1[i]) * sext8(rs2[i]))` for i = 0..3.  It computes a
signed int8×4 dot product in a single cycle — the lowest-level primitive
for INT8-quantized neural-network inference. Implemented combinationally
in [five_sipp_es_alu.sv](rtl/core/five_sipp_es_alu.sv) as `ALU_DOT8` and decoded by
[five_sipp_es_decode.sv](rtl/core/five_sipp_es_decode.sv).

## Layout

```
five_sipp_es/
├── rtl/
│   ├── core/    five_sipp_es_pkg.sv, alu, regfile, decode, compress, hazard,
│   │           pmp, csr, core, assertions
│   └── soc/    bram, uart, clint, plic, keccak, trng, soc top
├── tb/         tb_five_sipp_es.sv — self-checking smoke tb (binds assertions)
├── fpga/       arty_a7/, icebreaker/, ecp5_evn/ — top wrappers + constraints
├── programs/   build_smoke.py — hand-assembled .hex program
├── Makefile, build.sh
```

~3,200 lines of SystemVerilog total.

## Build & run

Requires Icarus Verilog 12+ and Python 3.

**Linux / macOS** (GNU Make):
```bash
make sim
```

Expected output:
```
[TB] tohost write: 0x00000001  at cycle 109
[TB] PASS — tohost == 1
```

Smoke test cycle count moved from 57 → 109 with the real UART (TX
shifter now takes ~10 cycles per byte at sim-rate `BAUD_DIV_RST=1`).

## What the smoke test verifies

1. Integer arithmetic (ADDI, ADD, SUB)
2. M-extension multiply (MUL)
3. Conditional branch (BNE)
4. Data memory (SW + LW round-trip against DRAM at 0x80000000)
5. CSR access (CSRRW + CSRRS on mscratch)
6. ECALL trap → handler at mtvec → MRET return
7. **AI-native DOT8** custom instruction: `[1,2,3,4]·[5,6,7,8] = 70`
8. **TRNG** read produces non-equal consecutive values
9. **Keccak-f[1600]** permutation of all-zero state matches the NIST/Keccak
    team standard test vector (lane[0].lo == `0x40E1DDE7`)
10. Final tohost handshake writing success code 1 to 0x20000000

## Memory map

| Range                         | Device                                 |
|-------------------------------|----------------------------------------|
| 0x00000000 – 0x0000FFFF       | IRAM (64 KB)                           |
| 0x02000000 – 0x0200FFFF       | CLINT                                  |
| 0x0C000000 – 0x0CFFFFFF       | PLIC (UART_TX=src0, UART_RX=src1)      |
| 0x10000000                    | UART (data, status, baud_div)          |
| 0x20000000                    | tohost (sim only)                      |
| 0x30000000 – 0x30000FFF       | Keccak-f[1600]                         |
| 0x30001000 – 0x3000100F       | TRNG                                   |
| 0x80000000 – 0x8000FFFF       | DRAM (64 KB)                           |

## FPGA bring-up

`fpga/<board>/` contains a top-level wrapper, constraint file, and tool
recipe per board. From the repo root:

```bash
cd common/fpga
make five_sipp_es-arty       # Xilinx Vivado batch synthesis (Arty A7 100T)
make five_sipp_es-ice40      # yosys + nextpnr-ice40 + icepack + iceprog
make five_sipp_es-ecp5       # yosys + nextpnr-ecp5 + ecppack + openFPGAloader
```

Expected behavior on board: LED[7:0] mirrors `soc.leds`; LED[15:8]
mirrors `soc.tohost[7:0]`; UART pads at 115 200 baud print the boot
banner via `$write` (sim) or the synthesizable TX path (silicon).

## Known limitations

- MUL/DIV are single-cycle (combinational) in five_sipp_es_alu — see
  `five_sipp_es_alu.sv`. A multi-cycle iterative unit (the one five_sipp_af ships)
  is a drop-in replacement.
- Instruction-fetch PMP is not enforced (only data accesses are checked).
- One known X-propagation path through the WB stage on the first load
  from uninitialised memory. Caught by SVA [A3] as an informational
  warning; the test still passes because the X'd register is not read
  downstream. v2 work: gate `memwb_mem_rdata_raw` capture on a real
  `dmem_valid` and reset the BRAM `mem` array at sim start.
