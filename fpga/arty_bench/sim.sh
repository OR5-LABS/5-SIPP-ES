#!/usr/bin/env bash
# ./sim.sh <firmware.mem>   run the benchmark SoC in Verilator (no board needed)
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd); R=$D/../../rtl; O=${SIM_DIR:-$D/build/sim}; mkdir -p $O; M=$(realpath "$1")
verilator --cc --exe --build -j 1 -O3 --x-assign fast --x-initial fast --noassert -CFLAGS -O2 -GBAUD=12500000 --top arty_soc -Wno-fatal -Wno-lint \
  --Mdir $O/obj -o sim $R/core/five_sipp_es_pkg.sv $(ls $R/core/*.sv | grep -v -e _pkg -e _assertions) \
  $D/rtl/arty_soc.sv $D/sim/main.cpp > $O/verilate.log 2>&1 || { grep -m10 %Error $O/verilate.log; tail -5 $O/verilate.log; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT; cp "$M" $W/firmware.mem; cd $W && $O/obj/sim
