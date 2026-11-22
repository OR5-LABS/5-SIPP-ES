#!/usr/bin/env bash
# ============================================================================
# run_isa.sh -- build and run the OFFICIAL riscv-tests ISA suites on the 5-SIPP-ES
# SoC testbench (tb/tb_five_sipp_es.sv, unmodified SoC).
#
#   ./run_isa.sh                      all suites: rv32ui rv32um rv32ua rv32uc
#                                     rv32uzbb rv32mi rv32si
#   ./run_isa.sh rv32ui rv32um        selected suites only
#   ISA_MARCH=rv32imac ./run_isa.sh   build every test with -march=rv32imac
#                                     (see run_isa_rvc.sh): the assembler then
#                                     emits compressed instructions throughout,
#                                     Zcb ones included (default: rv32ima,
#                                     32-bit code except the rv32uc suite's
#                                     own .option rvc)
#
# Sources: third_party/riscv-tests (vendored test bodies + test_macros.h, with
# LICENSE) and a 5-SIPP-ES adaptation of the riscv-test-env "p" environment
# (third_party/riscv-tests/env: code+data linked at 0x0 in IRAM, tohost at the
# SoC tohost register 0x2000_0000).  A test PASSes when its first tohost write
# is 1; any other value ((TESTNUM<<1)|1, or 1337-tagged for an unexpected
# trap), a halt, or the cycle budget running out is a FAIL.
#
# Tests that cannot run on this core are listed as SKIP with the reason (see
# SKIP below); they are never dropped silently.  Exit status is non-zero if
# any test fails to build or fails.
# ============================================================================
set -uo pipefail
cd "$(dirname "$0")"

if [ -z "${GCC:-}" ]; then
  for tuple in riscv-none-elf riscv32-unknown-elf riscv64-unknown-elf riscv-elf riscv64-elf; do
    if command -v "${tuple}-gcc" &>/dev/null; then
      GCC="${tuple}-gcc"
      OBJCOPY="${tuple}-objcopy"
      break
    fi
  done
fi
GCC="${GCC:-riscv-none-elf-gcc}"
OBJCOPY="${OBJCOPY:-riscv-none-elf-objcopy}"

RT=third_party/riscv-tests
MARCH="${ISA_MARCH:-rv32ima}"
# Extensions every suite is built with.  Zcb is only added to the compressed
# build: it implies Zca, so adding it to rv32ima would let the assembler
# compress that build too and the 32-bit-code run would no longer be one.
case "$MARCH" in
  rv32ima)  ARCH_EXT="_zicsr_zifencei_zbb" ;;
  rv32imac) ARCH_EXT="_zicsr_zifencei_zbb_zcb" ;;
  *) echo "ISA_MARCH must be rv32ima or rv32imac"; exit 1 ;;
esac
OUT=build/isa-$MARCH
SUITES="${*:-rv32ui rv32um rv32ua rv32uc rv32uzbb rv32mi rv32si}"
MAXCYC=200000

# Tests that cannot run on 5-SIPP-ES, with the reason.  Format: suite/test|reason
SKIP="
rv32si/dirty|needs Sv32 virtual memory (5-SIPP-ES has no MMU; satp is read-only zero)
rv32ui/ma_data|needs misaligned loads/stores in hardware (5-SIPP-ES traps them, as the spec permits; see rv32mi *-misaligned, ma_addr)
"

skip_reason() { printf '%s\n' "$SKIP" | sed -n "s#^$1|##p"; }

mkdir -p "$OUT" sim
if [ ! -x sim/tb_five_sipp_es ]; then
  bash ./build.sh
fi

pass=0; fail=0; skip=0; failed=""
for d in $SUITES; do
  # official suites live in $RT/isa, 5-SIPP-ES's directed suites in tests/isa
  if   [ -d "$RT/isa/$d" ];  then sdir="$RT/isa/$d"
  elif [ -d "tests/isa/$d" ]; then sdir="tests/isa/$d"
  else echo "unknown suite $d"; exit 1; fi
  # test list = the <suite>_sc_tests variable of the suite's Makefrag
  # (from its "=" line up to the next blank line, backslashes removed).
  # Carriage returns are dropped too: a vendored Makefrag checked out with
  # CRLF line endings would otherwise leave a stray CR on the last test name
  # of each line and every such test would be reported "source missing".
  tests=$(sed -n '/_sc_tests[[:space:]]*=/,/^[[:space:]]*$/p' "$sdir/Makefrag" \
          | sed '1d' | tr -d '\\\r')
  for t in $tests; do
    name="$d/$t"
    why=$(skip_reason "$name")
    if [ -n "$why" ]; then
      printf "  %-26s SKIP (%s)\n" "$name" "$why"; skip=$((skip+1)); continue
    fi
    src="$sdir/$t.S"
    if [ ! -f "$src" ]; then
      printf "  %-26s FAIL (source missing)\n" "$name"; fail=$((fail+1)); failed="$failed $name"; continue
    fi
    elf="$OUT/$d-$t.elf"; bin="$OUT/$d-$t.bin"; hex="$OUT/$d-$t.hex"
    if ! "$GCC" -march=${MARCH}${ARCH_EXT} -mabi=ilp32 -static -mcmodel=medany \
         -fvisibility=hidden -nostdlib -nostartfiles -Wl,--no-relax \
         -I "$RT/env" -I "$RT/isa/macros/scalar" -T "$RT/env/link.ld" \
         "$src" -o "$elf" > "$OUT/$d-$t.cc.log" 2>&1; then
      printf "  %-26s FAIL (build error, see %s)\n" "$name" "$OUT/$d-$t.cc.log"
      fail=$((fail+1)); failed="$failed $name"; continue
    fi
    "$OBJCOPY" -O binary -R .tohost "$elf" "$bin"
    python3 -c "
import sys
b = open(sys.argv[1], 'rb').read()
b += bytes((-len(b)) % 4)
with open(sys.argv[2], 'w') as f:
    for i in range(0, len(b), 4):
        f.write('%08x\n' % int.from_bytes(b[i:i+4], 'little'))
" "$bin" "$hex"
    log="$OUT/$d-$t.sim.log"
    ./sim/tb_five_sipp_es +IMEM="$hex" +MAXCYC=$MAXCYC +NOVCD > "$log" 2>&1
    th=$(sed -n 's/.*tohost write: 0x\([0-9a-fA-F]*\).*/\1/p' "$log" | head -1)
    if [ "$th" = "00000001" ] && ! grep -q '^ERROR' "$log"; then
      printf "  %-26s PASS\n" "$name"; pass=$((pass+1))
    else
      if [ -z "$th" ]; then
        why=$(grep -m1 -oE 'HALTED.*|timeout after [0-9]+ cycles' "$log"); why="no tohost write: ${why:-see log}"
      elif grep -q '^ERROR' "$log"; then
        why="assertion error: $(grep -m1 '^ERROR' "$log")"
      else
        v=$((16#$th))
        if [ $((v & 1337)) -eq 1337 ]; then why="tohost=0x$th (unexpected trap: TESTNUM|1337)"
        else why="tohost=0x$th (failing TESTNUM $((v >> 1)))"; fi
      fi
      printf "  %-26s FAIL (%s)\n" "$name" "$why"; fail=$((fail+1)); failed="$failed $name"
    fi
  done
done
echo "================================================================"
echo "ISA TOTAL ($MARCH): $pass passed, $fail failed, $skip skipped (of $((pass+fail+skip)))"
if [ "$fail" -ne 0 ]; then echo "ISA FAILED:$failed"; exit 1; fi
[ "$pass" -gt 0 ] || { echo "ISA: no tests ran"; exit 1; }
exit 0
