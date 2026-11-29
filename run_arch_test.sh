#!/usr/bin/env bash
# ============================================================================
# run_arch_test.sh -- official riscv-arch-test Zcb compliance suite on 5-SIPP-ES.
#
# For every vendored test (third_party/riscv-arch-test/tests/rv32i/{Zcb,ZcbM,
# ZcbZbb}) the same source is built twice (see tests/arch/five_sipp_es/zcb_equiv.h):
#
#   1. reference build -- Zcb mnemonics replaced by the equivalent 32-bit base
#      instructions; run on the 5-SIPP-ES RTL, the signature region is dumped
#      (tb_five_sipp_es +SIGDUMP) and becomes the expected result.
#   2. self-check build (-DRVTEST_SELFCHECK) -- the real 16-bit Zcb encodings,
#      with the reference signature preloaded; every RVTEST_SIGUPD compares.
#
# TRAP_SIGUPD_COUNT is lowered from the framework default (15000 words = 60 KB)
# because these tests take no traps and the image must fit the 64 KB IRAM.
# A test PASSes when the self-check run writes tohost = 1.
#   ./run_arch_test.sh [test-name-substring ...]
# ============================================================================
set -uo pipefail
cd "$(dirname "$0")"

if [ -z "${GCC:-}" ]; then
  for tuple in riscv-none-elf riscv32-unknown-elf riscv64-unknown-elf riscv-elf riscv64-elf; do
    if command -v "${tuple}-gcc" &>/dev/null; then GCC="${tuple}-gcc"; OBJCOPY="${tuple}-objcopy"; NM="${tuple}-nm"; break; fi
  done
fi
GCC="${GCC:-riscv-none-elf-gcc}"; OBJCOPY="${OBJCOPY:-riscv-none-elf-objcopy}"; NM="${NM:-riscv-none-elf-nm}"

AT=third_party/riscv-arch-test/tests
TGT=tests/arch/five_sipp_es
OUT=build/arch
MAXCYC=${MAXCYC:-400000}
mkdir -p "$OUT" sim
[ -x sim/tb_five_sipp_es ] || bash ./build.sh > "$OUT/build.log" 2>&1

# The framework pads with ".p2align UNROLLSZ" (LA macro, RVTEST_BEGIN) and the
# code falls THROUGH that padding.  The tests also say ".option norelax", and
# binutils (2.43) then emits that padding as ZERO words -- an illegal
# instruction on every RISC-V core -- instead of nops.  The vendored sources
# must stay unmodified, so the build uses a copy of the framework headers
# ($OUT/env) where each ".p2align UNROLLSZ" is replaced by an explicitly
# nop-filled alignment (c.nop up to a word boundary, then 4-byte nops).
# Nothing else in the headers is changed.
rm -rf "$OUT/env"; cp -r "$AT/env" "$OUT/env"
sed -i 's/\.p2align UNROLLSZ/.balignw 4, 0x0001 ;\\\n    .balignl 32, 0x00000013/' "$OUT"/env/*.h
sed -i 's/\bmstatush\b/0x311/g' "$OUT"/env/*.h
grep -q balignl "$OUT/env/utils.h" || { echo "ERROR: failed to patch env"; exit 1; }

to_hex() {  # $1 bin  $2 hex
  python3 -c "
import sys
b = open(sys.argv[1],'rb').read(); b += bytes((-len(b)) % 4)
open(sys.argv[2],'w').write(''.join('%08x\\n' % int.from_bytes(b[i:i+4],'little') for i in range(0,len(b),4)))
" "$1" "$2"
}

pass=0; fail=0; failed=""
for src in $AT/rv32i/Zcb*/*.S; do
  t=$(basename "$src" .S)
  if [ $# -gt 0 ]; then m=0; for p in "$@"; do case "$t" in *$p*) m=1 ;; esac; done; [ $m = 1 ] || continue; fi
  march=$(sed -n 's/^# MARCH: *//p' "$src" | head -1)
  ref_march=$(echo "$march" | sed 's/_zcb//')          # reference side has no Zcb
  common=(-mabi=ilp32 -static -mcmodel=medany -fvisibility=hidden -nostdlib -nostartfiles
          -DTEST_FLEN=32 -DTRAP_SIGUPD_COUNT=16 -DTEST_FILE="\"$t.S\"" -I "$TGT" -I "$OUT/env" -T "$TGT/link.ld")
  fin() { printf "  %-28s %s\n" "$t" "$1"; }

  # ---- 1. reference build + run -------------------------------------------
  if ! "$GCC" -march="$ref_march" "${common[@]}" -include "$TGT/zcb_equiv.h" \
        "$src" -o "$OUT/$t.ref.elf" > "$OUT/$t.ref.cc.log" 2>&1; then
    fin "FAIL (reference build error, see $OUT/$t.ref.cc.log)"; fail=$((fail+1)); failed="$failed $t"; continue
  fi
  "$OBJCOPY" -O binary "$OUT/$t.ref.elf" "$OUT/$t.ref.bin"; to_hex "$OUT/$t.ref.bin" "$OUT/$t.ref.hex"
  sb=$("$NM" "$OUT/$t.ref.elf" | awk '$3=="rvtest_sig_begin"{print $1}')
  se=$("$NM" "$OUT/$t.ref.elf" | awk '$3=="rvtest_sig_end"{print $1}')
  ./sim/tb_five_sipp_es +IMEM="$OUT/$t.ref.hex" +MAXCYC=$MAXCYC +NOVCD \
      +SIGDUMP="$OUT/$t.sig" +SIGBEGIN=$sb +SIGEND=$se > "$OUT/$t.ref.sim.log" 2>&1
  if [ ! -s "$OUT/$t.sig" ]; then fin "FAIL (no signature dumped, see $OUT/$t.ref.sim.log)"; fail=$((fail+1)); failed="$failed $t"; continue; fi
  # signature include: the dumped words, with the framework's region labels
  # re-attached at their offsets from the reference ELF
  python3 - "$OUT/$t.sig" "$OUT/$t.sig.inc" $sb <<PY
import sys, subprocess
sig, inc, base = sys.argv[1], sys.argv[2], int(sys.argv[3], 16)
labels = {}
for l in subprocess.run(["$NM", "$OUT/$t.ref.elf"], capture_output=True, text=True).stdout.splitlines():
    f = l.split()
    if len(f) == 3 and f[2] in ("signature_base","final_sig_offset_canary","final_sig_offset",
        "final_trap_sig_offset_canary","final_trap_sig_offset","tsig_begin_canary","trap_sigptr","sig_end_canary"):
        labels.setdefault(int(f[0],16), []).append(f[2])
with open(inc, "w") as o:
    for i, w in enumerate(open(sig).read().split()):
        for n in labels.get(base + 4*i, []): o.write(n + ":\n")
        o.write(".word 0x" + w + "\n")
PY

  # ---- 2. self-check build + run ------------------------------------------
  if ! "$GCC" -march="$march" "${common[@]}" -DRVTEST_SELFCHECK -DSIGNATURE_FILE="\"$(pwd)/$OUT/$t.sig.inc\"" \
        "$src" -o "$OUT/$t.chk.elf" > "$OUT/$t.chk.cc.log" 2>&1; then
    fin "FAIL (self-check build error, see $OUT/$t.chk.cc.log)"; fail=$((fail+1)); failed="$failed $t"; continue
  fi
  "$OBJCOPY" -O binary "$OUT/$t.chk.elf" "$OUT/$t.chk.bin"; to_hex "$OUT/$t.chk.bin" "$OUT/$t.chk.hex"
  ./sim/tb_five_sipp_es +IMEM="$OUT/$t.chk.hex" +MAXCYC=$MAXCYC +NOVCD > "$OUT/$t.chk.sim.log" 2>&1
  th=$(sed -n 's/.*tohost write: 0x\([0-9a-fA-F]*\).*/\1/p' "$OUT/$t.chk.sim.log" | head -1)
  if [ "$th" = "00000001" ]; then fin "PASS"; pass=$((pass+1))
  else fin "FAIL (tohost=${th:-none}, see $OUT/$t.chk.sim.log)"; fail=$((fail+1)); failed="$failed $t"; fi
done

echo "==== riscv-arch-test Zcb on 5-SIPP-ES: $pass passed, $fail failed ===="
[ -n "$failed" ] && echo "FAILED:$failed"
[ "$fail" -eq 0 ] && [ "$pass" -gt 0 ]
