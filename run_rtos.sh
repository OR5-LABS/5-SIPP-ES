#!/usr/bin/env bash
# run_rtos.sh -- build the FreeRTOS demo and run it on the SoC testbench.
#   positive : preemptive tick on  -> tohost = 1
#   control  : tick never armed    -> must NOT reach tohost = 1
# Needs riscv-none-elf-gcc (RISCV_TC=<bin dir>) and the simulator built by build.sh.
set -uo pipefail
cd "$(dirname "$0")"
[ -x sim/tb_five_sipp_es ] || bash build.sh > /dev/null || { echo "build.sh FAILED"; exit 1; }
bash rtos/build_rtos.sh > sim/rtos_build.log 2>&1 || { tail -5 sim/rtos_build.log; echo "[RTOS] build : FAIL"; exit 1; }
fail=0
run() { ./sim/tb_five_sipp_es +IMEM="rtos/build/freertos$1.hex" +NOVCD +MAXCYC="$2" 2>&1; }
log=$(run "" 2000000)
if grep -q '^\[TB\] PASS' <<< "$log" && ! grep -q '^ERROR\|%Error' <<< "$log"; then echo "[RTOS] preemptive demo : PASS"
else echo "[RTOS] preemptive demo : FAIL"; tail -5 <<< "$log"; fail=1; fi
log=$(run "_notick" 2000000)
if grep -q '^\[TB\] PASS' <<< "$log"; then echo "[RTOS] no-tick control : FAIL (completed without the tick)"; fail=1
else echo "[RTOS] no-tick control : PASS (stalls as expected)"; fi
exit $fail
