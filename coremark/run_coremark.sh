#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

ITERS="${1:-10}"
echo "Building CoreMark for simulation (${ITERS} iterations)..."
./src/build_coremark.sh "${ITERS}"

if [ ! -f ../sim/tb_five_sipp_es ]; then
  echo "Building 5-SIPP-ES simulator with Verilator..."
  (cd .. && bash ./build.sh)
fi

echo "Running CoreMark on 5-SIPP-ES simulation..."
LOG=src/coremark_sim.log
../sim/tb_five_sipp_es +IMEM=src/coremark.hex +MAXCYC=10000000 +NOVCD | tee "$LOG"

if grep -aqE '\[TB\] (FAIL|TIMEOUT)|Errors detected' "$LOG" \
   || ! grep -aqE '^\[TB\] PASS' "$LOG" \
   || ! grep -aq 'Correct operation validated' "$LOG"; then
  echo "CoreMark: FAIL"; exit 1
fi
echo "CoreMark: PASS"
