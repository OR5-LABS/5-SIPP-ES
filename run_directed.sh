#!/usr/bin/env bash
# run_directed.sh -- assemble sw/directed/*.S and run each on the SoC testbench.
# Every program checks itself and writes 1 (PASS) or 2 (FAIL) to tohost.
# Needs a RISC-V GCC (riscv-none-elf-* or riscv64-unknown-elf-*; RISCV_TC=<bin dir>)
# and the simulator built by build.sh.
set -uo pipefail
cd "$(dirname "$0")"
P=""; for c in "${RISCV_TC:+$RISCV_TC/}riscv-none-elf-" riscv-none-elf- riscv64-unknown-elf-; do
  command -v "${c}gcc" > /dev/null 2>&1 && { P=$c; break; }; done
[ -n "$P" ] || { echo "no RISC-V GCC found (set RISCV_TC)"; exit 1; }
[ -x sim/tb_five_sipp_es ] || bash build.sh > /dev/null || { echo "build.sh FAILED"; exit 1; }
O=programs/build/directed; mkdir -p $O; fail=0
for t in sw/directed/*.S; do
  n=$(basename "$t" .S)
  if "${P}gcc" -march=rv32imac_zicsr_zifencei -mabi=ilp32 -nostdlib -nostartfiles -static -Wl,--no-relax \
       -T sw/directed/link.ld "$t" -o $O/$n.elf && "${P}objcopy" -O binary $O/$n.elf $O/$n.bin \
     && python3 sw/bin2hex.py $O/$n.bin $O/$n.hex > /dev/null; then
    log=$(./sim/tb_five_sipp_es +IMEM=$O/$n.hex +NOVCD 2>&1)
    if grep -q '^\[TB\] PASS' <<< "$log" && ! grep -q '^ERROR\|%Error' <<< "$log"; then echo "[DIRECTED] $n : PASS"
    else echo "[DIRECTED] $n : FAIL"; fail=1; fi
  else echo "[DIRECTED] $n : FAIL (did not assemble)"; fail=1; fi
done
exit $fail
