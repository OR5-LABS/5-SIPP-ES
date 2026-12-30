#!/usr/bin/env bash
# verif/lockstep/run.sh [first seed] [seeds] [instructions per seed]
#
# Runs random programs on the RTL and on an independent instruction-set model
# (lockstep.cpp) and compares every retired instruction (PC, register, value), every
# store and every trap (PC, cause, tval).  Stimuli: RV32IMAC/Zbb/Zcb/DOT8, compressed and
# straddling code, self-modifying code with FENCE.I, illegal instructions (also codes that differ from a
# defined one only in a field that must be zero, and unused MISC-MEM codes), M/S/U modes,
# delegation, MPRV, TW/TSR, random PMP regions (locked ones too) on code and data,
# timer/software/external interrupts (the highest-priority one must be taken), the CLIC-style controller, WFI and data wait states.
#
# A seed may lock a PMP region over its own trap handler.  Core and model then trap forever
# in agreement; the seed ends early and says so.
#
# Not checked: mcycle/cycle values, software-raised interrupts (mip/sip writes), the SoC
# and its peripherals; sw/directed covers those.
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd); R=$D/../../rtl/core; O=${SIM_DIR:-$D/../../build/lockstep}; mkdir -p "$O"
verilator --cc --exe --build -j ${JOBS:-2} -O3 --noassert -CFLAGS "-O2 -w" --top dut -Wno-fatal -Wno-lint --Mdir "$O" -o sim \
  "$R/five_sipp_es_pkg.sv" $(ls "$R"/*.sv | grep -v -e _pkg -e _assertions) "$D/dut.sv" "$D/lockstep.cpp" \
  > "$O/build.log" 2>&1 || { grep -m10 -i error "$O/build.log"; exit 1; }
"$O/sim" "${1:-1}" "${2:-20}" "${3:-10000}" 0x17FF
