#!/usr/bin/env bash
# ============================================================================
# run_arch_test.sh -- build and run the OFFICIAL riscv-arch-test Zcb tests on
# the Vajra SoC testbench (tb/tb_vajra.sv, unmodified SoC).
#
#   ./run_arch_test.sh                    all 11 Zcb tests
#   ./run_arch_test.sh Zcb-c.not-00       selected tests (name or substring)
#
# Sources: third_party/riscv-arch-test (the Zcb / ZcbM / ZcbZbb test bodies and
# the framework headers they include, with the Apache-2.0 LICENSE) plus the
# Vajra target files in tests/arch/vajra (rvtest_config.h, rvmodel_macros.h,
# link.ld and zcb_equiv.h).
#
# The framework's tests are self-checking: the signature region of the ELF is
# preloaded with the expected results and every RVTEST_SIGUPD compares instead
# of storing, so the program itself prints
#   RVCP-SUMMARY: TEST PASSED|FAILED - Test File "<name>"
# and halts through RVMODEL_HALT_PASS / RVMODEL_HALT_FAIL, which write 1 or 3
# to the SoC tohost register at 0x2000_0000.  A test PASSes here when its first
# tohost write is 1 AND its summary line says PASSED.
#
# Upstream the expected results come from the Sail reference model.  Vajra has
# no reference model, so each test is instead built twice from the same
# vendored source:
#
#   1. the reference build replaces every Zcb mnemonic with the 32-bit
#      instruction the Zcb specification defines it to be equivalent to
#      (tests/arch/vajra/zcb_equiv.h) and is assembled for a march WITHOUT Zcb,
#      so a mnemonic that slipped through would fail to assemble.  It runs on
#      the Vajra RTL in signature mode and its signature region is dumped from
#      IRAM by the testbench (+SIGDUMP).
#
#   2. the self-check build assembles the real 16-bit Zcb encodings and is
#      preloaded with that signature.
#
# The two builds therefore differ in exactly one thing -- whether the operation
# is performed by a Zcb instruction or by the base instruction it stands for --
# so a mismatch means the compressed encoding was decoded or executed wrongly.
# The 32-bit instructions the reference side relies on (lbu/lhu/lh/sb/sh/andi/
# xori, mul, sext.b/sext.h/zext.h) are all covered by the official riscv-tests
# suites that run_isa.sh runs, and the 16-bit encodings come from the
# assembler, not from this project.
#
# Exit status is non-zero if any test fails to build, fails, or times out.
# ============================================================================
set -uo pipefail
cd "$(dirname "$0")"

TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"; NM="$TC/riscv-none-elf-nm"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"

AT=third_party/riscv-arch-test
DUT=tests/arch/vajra
OUT=build/arch-test
MAXCYC=4000000

# Zcb needs Zca (compressed), M (c.mul) and Zbb (c.sext.b / c.sext.h /
# c.zext.h); the reference build is the same minus Zcb.
MARCH_DUT=rv32imac_zicsr_zifencei_zbb_zcb
MARCH_REF=rv32imac_zicsr_zifencei_zbb

mkdir -p "$OUT" sim

echo "Compiling Vajra SoC testbench ..."
if ! "$IVL" -g2012 -I rtl/core -I rtl/soc -o sim/tb_vajra_arch \
  rtl/core/vajra_pkg.sv rtl/core/vajra_alu.sv rtl/core/vajra_regfile.sv \
  rtl/core/vajra_decode.sv rtl/core/vajra_compress.sv rtl/core/vajra_hazard.sv \
  rtl/core/vajra_pmp.sv rtl/core/vajra_csr.sv rtl/core/vajra_core.sv \
  rtl/soc/vajra_bram.sv rtl/soc/vajra_uart.sv rtl/soc/vajra_clint.sv \
  rtl/soc/vajra_plic.sv rtl/soc/vajra_clic.sv rtl/soc/vajra_keccak.sv rtl/soc/vajra_trng.sv \
  rtl/soc/vajra_gpio.sv rtl/soc/vajra_pwm.sv rtl/soc/vajra_wdt.sv rtl/soc/vajra_spi.sv \
  rtl/soc/vajra_soc.sv rtl/core/vajra_assertions.sv tb/tb_vajra.sv > "$OUT/iverilog.log" 2>&1; then
  cat "$OUT/iverilog.log"; echo "ARCH: testbench compile error"; exit 1
fi

elf2hex() {   # $1 = elf, $2 = hex
  "$OBJCOPY" -O binary "$1" "$1.bin" || return 1
  python3 -c "
import sys
b = open(sys.argv[1], 'rb').read()
b += bytes((-len(b)) % 4)
with open(sys.argv[2], 'w') as f:
    for i in range(0, len(b), 4):
        f.write('%08x\n' % int.from_bytes(b[i:i+4], 'little'))
" "$1.bin" "$2"
}

sym() {       # $1 = elf, $2 = symbol -> hex address
  "$NM" "$1" | awk -v s="$2" '$3 == s { print $1; exit }'
}

# Turn the dumped signature into the assembler include the self-check build
# preloads its signature region with.  This is the same transformation the
# framework's own sig_modify.py performs: prefix every word with .word and put
# back the labels the framework locates by their canary values.
mk_results() {   # $1 = dumped signature, $2 = .results to write
  awk '
    { line[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        if (i == NR) print "sig_end_canary:"
        print ".word 0x" line[i]
        if (index(line[i], "4b8e2d17")) print "final_sig_offset:"
        if (index(line[i], "7a110ff5")) print "final_trap_sig_offset:"
        if (index(line[i], "d3a91f6c")) print "trap_sigptr:"
      }
    }' "$1" > "$2"
}

# Collect the tests: every .S under the vendored Zcb suites, optionally
# filtered by the names given on the command line.
all_tests=$(ls "$AT"/tests/rv32i/Zcb/*.S "$AT"/tests/rv32i/ZcbM/*.S \
               "$AT"/tests/rv32i/ZcbZbb/*.S 2>/dev/null | sort)
if [ "$#" -gt 0 ]; then
  sel=""
  for pat in "$@"; do
    hit=$(printf '%s\n' $all_tests | grep -F "$pat")
    [ -n "$hit" ] || { echo "no test matches '$pat'"; exit 1; }
    sel="$sel $hit"
  done
  all_tests=$sel
fi
[ -n "$all_tests" ] || { echo "ARCH: no tests found under $AT"; exit 1; }

pass=0; fail=0; failed=""
for src in $all_tests; do
  name=$(basename "$src" .S)
  sdir=$(dirname "$src")
  base="$OUT/$name"

  # -mno-relax matches the .option norelax the framework sets for the whole
  # test.  It also has to be on the command line: the assembler fills code
  # alignment padding when the object is written out, and by then the test's
  # trailing .option pop has turned relaxation back on, which makes it emit
  # zero bytes (an illegal instruction) instead of NOPs into the padding the
  # entry sequence runs straight through.
  cflags="-mabi=ilp32 -static -mcmodel=medany -nostdlib -O0 -g
          -mno-relax -Wl,--no-relax
          -I $DUT -I $AT/tests/env -I $sdir -T $DUT/link.ld
          -DXLEN=32 -DTEST_FLEN=32 -DTRAP_SIGUPD_COUNT=16 -DTEST_FILE=\"$name.S\""

  # ---- 1. reference build: Zcb mnemonics replaced by their equivalents -----
  if ! "$GCC" -march=$MARCH_REF $cflags -DSIGNATURE -include "$DUT/zcb_equiv.h" \
       "$src" -o "$base.ref.elf" > "$base.ref.cc.log" 2>&1; then
    printf "  %-24s FAIL (reference build error, see %s)\n" "$name" "$base.ref.cc.log"
    fail=$((fail+1)); failed="$failed $name"; continue
  fi
  sigb=$(sym "$base.ref.elf" rvtest_sig_begin)
  sige=$(sym "$base.ref.elf" rvtest_sig_end)
  if [ -z "$sigb" ] || [ -z "$sige" ]; then
    printf "  %-24s FAIL (no signature symbols in the reference build)\n" "$name"
    fail=$((fail+1)); failed="$failed $name"; continue
  fi
  elf2hex "$base.ref.elf" "$base.ref.hex" || {
    printf "  %-24s FAIL (reference image conversion)\n" "$name"
    fail=$((fail+1)); failed="$failed $name"; continue; }

  "$VVP" -n sim/tb_vajra_arch +IMEM="$base.ref.hex" +MAXCYC=$MAXCYC +NOVCD \
         +SIGDUMP="$base.sig" +SIGBEGIN="$sigb" +SIGEND="$sige" > "$base.ref.log" 2>&1
  th=$(sed -n 's/.*tohost write: 0x\([0-9a-fA-F]*\).*/\1/p' "$base.ref.log" | head -1)
  if [ "$th" != "00000001" ] || [ ! -s "$base.sig" ]; then
    printf "  %-24s FAIL (reference run did not finish cleanly, see %s)\n" "$name" "$base.ref.log"
    fail=$((fail+1)); failed="$failed $name"; continue
  fi
  if grep -q '[^0-9a-f]' "$base.sig"; then
    printf "  %-24s FAIL (reference signature has undefined words, see %s)\n" "$name" "$base.sig"
    fail=$((fail+1)); failed="$failed $name"; continue
  fi
  mk_results "$base.sig" "$base.results"

  # ---- 2. self-check build: the real Zcb encodings ------------------------
  if ! "$GCC" -march=$MARCH_DUT $cflags -DRVTEST_SELFCHECK \
       -DSIGNATURE_FILE="\"$PWD/$base.results\"" \
       "$src" -o "$base.elf" > "$base.cc.log" 2>&1; then
    printf "  %-24s FAIL (build error, see %s)\n" "$name" "$base.cc.log"
    fail=$((fail+1)); failed="$failed $name"; continue
  fi
  elf2hex "$base.elf" "$base.hex" || {
    printf "  %-24s FAIL (image conversion)\n" "$name"
    fail=$((fail+1)); failed="$failed $name"; continue; }

  "$VVP" -n sim/tb_vajra_arch +IMEM="$base.hex" +MAXCYC=$MAXCYC +NOVCD > "$base.log" 2>&1
  th=$(sed -n 's/.*tohost write: 0x\([0-9a-fA-F]*\).*/\1/p' "$base.log" | head -1)
  summary=$(grep -ao 'RVCP-SUMMARY: TEST [A-Z]*' "$base.log" | head -1)

  if [ "$th" = "00000001" ] && [ "$summary" = "RVCP-SUMMARY: TEST PASSED" ] \
     && ! grep -q '^ERROR' "$base.log"; then
    printf "  %-24s PASS\n" "$name"; pass=$((pass+1))
  else
    if [ -z "$th" ]; then
      why=$(grep -m1 -oE 'HALTED.*|timeout after [0-9]+ cycles' "$base.log")
      why="no tohost write: ${why:-see $base.log}"
    elif grep -q '^ERROR' "$base.log"; then
      why="assertion error: $(grep -m1 '^ERROR' "$base.log")"
    elif [ -n "$summary" ]; then
      why="$summary (tohost=0x$th)"
    else
      why="tohost=0x$th, no summary line (see $base.log)"
    fi
    printf "  %-24s FAIL (%s)\n" "$name" "$why"
    fail=$((fail+1)); failed="$failed $name"
  fi
done

echo "================================================================"
echo "ARCH-TEST TOTAL (Zcb): $pass passed, $fail failed (of $((pass+fail)))"
if [ "$fail" -ne 0 ]; then echo "ARCH-TEST FAILED:$failed"; exit 1; fi
[ "$pass" -gt 0 ] || { echo "ARCH-TEST: no tests ran"; exit 1; }
exit 0
