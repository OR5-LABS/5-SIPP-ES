#!/usr/bin/env bash
# run.sh <spike source> <spike build> <work dir> <first seed> <seeds> <instructions> [plant]
# 5-SIPP-ES against Spike (linked as a library) with random programs: M, S and U mode, delegation, PMP, MPRV, interrupts,
# WFI, data wait states, illegal codes. Before every instruction the whole trap state is compared, after it the register
# and the stores. With "plant": instead, one decoding bug at a time in a copy of the RTL; each must be found, otherwise the exit code is 1.
# Not covered here: the CLIC-style controller, DOT8, SFENCE.VMA as a no-op (Spike traps it without address translation);
# verif/lockstep covers these.
set -uo pipefail
S=$(realpath "$1") B=$(realpath "$2") W=$(mkdir -p "$3" && realpath "$3") a=$4 n=$5 N=$6; H=$(cd "$(dirname "$0")" && pwd); export OBJCACHE=
one(){ # name, RTL
  bash "$H/build.sh" "$S" "$B" "$W/$1" "$H" "-I$2 $2/five_sipp_es_pkg.sv $(ls "$2"/*.sv | grep -v -e _pkg -e _assertions | tr '\n' ' ')" && { echo "== $1"; "$W/$1/sim" "$a" "$n" "$N"; }; }
R=$(realpath "$H/../../rtl/core")
if [ "${7:-}" = plant ]; then
  python3 "$H/plant.py" "$R" "$W/rtl" | while read -r b; do one "$b" "$W/rtl/$b" 2>&1 < /dev/null | grep -aE '^==|^OK|DIFFERENCE seed' | head -2; done | tee "$W/plant.txt"
  p=$(python3 "$H/plant.py" "$R" "$W/rtl" | wc -l) || { echo "not every bug could be planted"; exit 1; }
  f=$(grep -ac '^DIFFERENCE seed' "$W/plant.txt"); echo "found: $f of $p"; [ "$p" -gt 0 ] && [ "$f" = "$p" ]
else one default "$R"; fi
