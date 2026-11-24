#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

ITERATIONS="${1:-1000}"

echo "Building CoreMark for 5-SIPP-ES on Artix-7 100T (${ITERATIONS} iterations)..."
./src/build_coremark.sh "${ITERATIONS}"

BUILD_DIR="../fpga/arty_a7/build"
mkdir -p "${BUILD_DIR}"
cp src/coremark.hex "${BUILD_DIR}/firmware.mem"

echo "Running Vivado synthesis for Arty A7-100T..."
cd ../fpga/arty_a7

if [ -z "${VIVADO_SETTINGS:-}" ]; then
    if [ -f "${HOME}/Vivado/2023.2/settings64.sh" ]; then
        VIVADO_SETTINGS="${HOME}/Vivado/2023.2/settings64.sh"
    elif [ -f "/tools/Xilinx/Vivado/2023.2/settings64.sh" ]; then
        VIVADO_SETTINGS="/tools/Xilinx/Vivado/2023.2/settings64.sh"
    elif [ -f "/opt/Xilinx/Vivado/2023.2/settings64.sh" ]; then
        VIVADO_SETTINGS="/opt/Xilinx/Vivado/2023.2/settings64.sh"
    fi
fi
if [ -n "${VIVADO_SETTINGS:-}" ] && [ -f "$VIVADO_SETTINGS" ]; then
    source "$VIVADO_SETTINGS"
fi

if ! command -v vivado &> /dev/null; then
    echo "ERROR: vivado not found in PATH."
    exit 1
fi

vivado -mode batch -source five_sipp_es_arty_a7.tcl -tclargs "$(pwd)/../.." "$BUILD_DIR"
echo "Bitstream generated at fpga/arty_a7/build/five_sipp_es_arty_a7.bit"
