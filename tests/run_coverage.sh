#!/usr/bin/env bash
# ==============================================================================
# tests/run_coverage.sh — Aggregated RTL Line Coverage for 5-SIPP-ES (Verilator)
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

COVDIR="sim/cov"
mkdir -p "$COVDIR/dats"
rm -f "$COVDIR"/dats/*.dat

CELLS=(
  rtl/core/five_sipp_es_pkg.sv
  rtl/core/five_sipp_es_alu.sv
  rtl/core/five_sipp_es_regfile.sv
  rtl/core/five_sipp_es_decode.sv
  rtl/core/five_sipp_es_compress.sv
  rtl/core/five_sipp_es_hazard.sv
  rtl/core/five_sipp_es_pmp.sv
  rtl/core/five_sipp_es_csr.sv
  rtl/core/five_sipp_es_core.sv
  rtl/soc/five_sipp_es_bram.sv
  rtl/soc/five_sipp_es_uart.sv
  rtl/soc/five_sipp_es_clint.sv
  rtl/soc/five_sipp_es_plic.sv
  rtl/soc/five_sipp_es_clic.sv
  rtl/soc/five_sipp_es_keccak.sv
  rtl/soc/five_sipp_es_trng.sv
  rtl/soc/five_sipp_es_gpio.sv
  rtl/soc/five_sipp_es_pwm.sv
  rtl/soc/five_sipp_es_wdt.sv
  rtl/soc/five_sipp_es_spi.sv
  rtl/soc/five_sipp_es_soc.sv
)

VFLAGS="-Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNOPTFLAT -Wno-LATCH -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN -Irtl/core -Irtl/soc --binary --coverage-line -j 0"

echo "[COV-BUILD] Compiling coverage simulators..."
verilator $VFLAGS "${CELLS[@]}" tb/tb_five_sipp_es.sv \
  --top-module tb_five_sipp_es -Mdir "$COVDIR/obj_soc" -o "../tb_soc" > /dev/null

verilator $VFLAGS rtl/core/five_sipp_es_pkg.sv rtl/core/five_sipp_es_compress.sv tb/tb_five_sipp_es_compress.sv \
  --top-module tb_five_sipp_es_compress -Mdir "$COVDIR/obj_compress" -o "../tb_compress" > /dev/null

verilator $VFLAGS rtl/soc/five_sipp_es_uart.sv tb/tb_five_sipp_es_uart.sv \
  --top-module tb_five_sipp_es_uart -Mdir "$COVDIR/obj_uart" -o "../tb_uart" > /dev/null

# Assemble programs
PYTHON="${PYTHON:-python3}"
"$PYTHON" programs/build_smoke.py > /dev/null
"$PYTHON" programs/build_irq.py  pos > /dev/null
"$PYTHON" programs/build_irq.py  neg > /dev/null
"$PYTHON" programs/build_plic.py pos > /dev/null
"$PYTHON" programs/build_plic.py neg > /dev/null
"$PYTHON" programs/build_clic.py pos > /dev/null
"$PYTHON" programs/build_clic.py nopre > /dev/null
"$PYTHON" programs/build_clic.py noen > /dev/null
"$PYTHON" programs/build_gpio.py pos > /dev/null
"$PYTHON" programs/build_gpio.py neg > /dev/null
"$PYTHON" programs/build_pwm.py  pos > /dev/null
"$PYTHON" programs/build_pwm.py  neg > /dev/null
"$PYTHON" programs/build_wdt.py  pos > /dev/null
"$PYTHON" programs/build_wdt.py  neg > /dev/null
"$PYTHON" programs/build_spi.py  pos > /dev/null
"$PYTHON" programs/build_spi.py  neg > /dev/null

# Compile ASM coverage test
TCP=$(command -v riscv-none-elf-gcc || command -v riscv32-unknown-elf-gcc || command -v riscv64-unknown-elf-gcc)
TCP_DIR=$(dirname "$TCP")
PREFIX=$(basename "$TCP" | sed 's/-gcc$//')
GCC="$TCP_DIR/$PREFIX-gcc"
OBJCOPY="$TCP_DIR/$PREFIX-objcopy"

"$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0 \
  programs/five_sipp_es_cov.S -o programs/build/five_sipp_es_cov.elf
"$OBJCOPY" -O binary programs/build/five_sipp_es_cov.elf programs/build/five_sipp_es_cov.bin
python3 -c '
with open("programs/build/five_sipp_es_cov.bin", "rb") as f:
    b = f.read()
pad = (4 - len(b) % 4) % 4
b += b"\x00" * pad
with open("programs/build/five_sipp_es_cov.hex", "w") as out:
    for i in range(0, len(b), 4):
        w = int.from_bytes(b[i:i+4], "little")
        out.write(f"@{i//4:04x} {w:08x}\n")
'

echo "[COV-RUN] Running unit testbenches..."
./"$COVDIR"/tb_compress +verilator+coverage+file+"$COVDIR"/dats/compress.dat > /dev/null
./"$COVDIR"/tb_uart +verilator+coverage+file+"$COVDIR"/dats/uart.dat > /dev/null

echo "[COV-RUN] Running directed SoC programs..."
./"$COVDIR"/tb_soc +IMEM=programs/build/five_sipp_es_cov.hex +MAXCYC=500000 +verilator+coverage+file+"$COVDIR"/dats/cov_asm.dat > /dev/null

for hex in programs/build/*.hex; do
  [ -f "$hex" ] || continue
  tname=$(basename "$hex" .hex)
  ./"$COVDIR"/tb_soc +IMEM="$hex" +MAXCYC=100000 +verilator+coverage+file+"$COVDIR/dats/${tname}.dat" > /dev/null 2>&1 || true
done

echo "[COV-RUN] Running Berkeley ISA test suites..."
for d in build/isa-rv32ima build/isa-rv32imac; do
  if [ -d "$d" ]; then
    for hex in "$d"/*.hex; do
      [ -f "$hex" ] || continue
      tname=$(basename "$hex" .hex)
      ./"$COVDIR"/tb_soc +IMEM="$hex" +MAXCYC=100000 +verilator+coverage+file+"$COVDIR/dats/${tname}.dat" > /dev/null 2>&1 || true
    done
  fi
done

echo "[COV-REPORT] Generating annotated coverage report..."
rm -rf "$COVDIR/ann_all"
mkdir -p "$COVDIR/ann_all"
verilator_coverage --annotate "$COVDIR/ann_all" --annotate-min 1 --annotate-all "$COVDIR"/dats/*.dat > /dev/null

python3 - << 'PY'
import os, glob, re

files = glob.glob("sim/cov/ann_all/*")
mod_stats = {}
core_hit = 0
core_total = 0

cov_re = re.compile(r"^(\s*\d+|%[0-9a-fA-F]+)\s")

for f in sorted(files):
    bn = os.path.basename(f)
    if not (bn.endswith(".sv") or bn.endswith(".v")): continue
    if bn.startswith("tb_") or "assert" in bn or "ram" in bn: continue
    hit = 0
    total = 0
    with open(f, "r", errors="ignore") as fp:
        for line in fp:
            if "verilator_coverage:" in line: continue
            m = cov_re.match(line)
            if m:
                token = m.group(1).strip()
                total += 1
                if not token.startswith("%"):
                    hit += 1
    if total > 0:
        mod_stats[bn] = (hit, total, (hit/total)*100)
        core_hit += hit
        core_total += total

print(f"\n=================================================================")
print(f"       5-SIPP-ES AGGREGATE RTL LINE COVERAGE: {core_hit/core_total*100:.2f}% ({core_hit}/{core_total})")
print(f"=================================================================\n")
for m, (h, t, p) in sorted(mod_stats.items(), key=lambda x: x[1][2], reverse=True):
    print(f"{m:32s}: {h:4d} / {t:4d} ({p:6.2f}%)")
print("-" * 55)
PY
