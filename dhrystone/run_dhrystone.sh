#!/usr/bin/env bash
# run_dhrystone.sh — build Dhrystone and run it on 5-SIPP-ES simulation.
# Usage: ./run_dhrystone.sh [NUMBER_OF_RUNS]
set -euo pipefail
cd "$(dirname "$0")"

RUNS="${1:-1000}"

echo "Building Dhrystone for simulation (${RUNS} runs)..."
./src/build_dhrystone.sh "${RUNS}"

if [ ! -f ../sim/tb_five_sipp_es ]; then
  echo "Building 5-SIPP-ES simulator with Verilator..."
  (cd .. && bash ./build.sh)
fi

echo "Running Dhrystone on 5-SIPP-ES simulation..."
LOG=src/dhrystone_sim.log
../sim/tb_five_sipp_es +IMEM=src/dhrystone.hex +MAXCYC=10000000 +NOVCD | tee "$LOG"

if grep -aqE '\[TB\] (FAIL|TIMEOUT)' "$LOG" || ! grep -aqE '^\[TB\] PASS' "$LOG"; then
  echo "Dhrystone: FAIL"; exit 1
fi
echo "Dhrystone: PASS"
