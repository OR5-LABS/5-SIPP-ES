#!/usr/bin/env bash
# formal/run_formal.sh — Run SymbiYosys BMC / Verilator formal elaboration check
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v sby &>/dev/null; then
  echo "Running SymbiYosys bounded model check..."
  sby -f formal/five_sipp_es.sby
else
  echo "sby not on PATH; running Verilator --lint-only formal SVA elaboration check..."
  C=rtl/core
  verilator --lint-only -Wall -DFORMAL -DRISCV_FORMAL \
    -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINMISSING -Wno-TIMESCALEMOD -Wno-UNDRIVEN -Wno-PINCONNECTEMPTY \
    -I$C \
    $C/five_sipp_es_pkg.sv \
    $C/five_sipp_es_alu.sv \
    $C/five_sipp_es_regfile.sv \
    $C/five_sipp_es_decode.sv \
    $C/five_sipp_es_compress.sv \
    $C/five_sipp_es_hazard.sv \
    $C/five_sipp_es_pmp.sv \
    $C/five_sipp_es_csr.sv \
    $C/five_sipp_es_core.sv \
    formal/five_sipp_es_formal.sv --top-module five_sipp_es_formal
  echo "FORMAL ELABORATION: PASS (install sby + z3 to execute full BMC depth=25)"
fi
