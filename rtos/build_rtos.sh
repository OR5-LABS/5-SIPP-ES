#!/usr/bin/env bash
# ============================================================================
# build_rtos.sh — compile real FreeRTOS + 5-SIPP-ES BSP + demo app into a 5-SIPP-ES
# IRAM hex image.  Produces two images:
#   build/freertos.hex        — preemptive demo (CLINT tick enabled)
#   build/freertos_notick.hex — NEGATIVE CONTROL (tick timer never armed)
#
# Requires the RV32 bare-metal toolchain on PATH (riscv-none-elf-gcc).
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

TC="${RISCV_TC:-/d/Projects/Hardware-FPGA/toolchains/riscv/xpack-riscv-none-elf-gcc-15.2.0-1/bin}"
CC="$TC/riscv-none-elf-gcc"
OBJCOPY="$TC/riscv-none-elf-objcopy"
OBJDUMP="$TC/riscv-none-elf-objdump"
SIZE="$TC/riscv-none-elf-size"

K=FreeRTOS-Kernel
PORT=$K/portable/GCC/RISC-V
CHIPX=$PORT/chip_specific_extensions/RISCV_no_extensions

ARCH="-march=rv32imac_zicsr -mabi=ilp32"
INCLUDES="-I bsp -I $K/include -I $PORT -I $CHIPX"
CFLAGS="$ARCH -Os -g -ffreestanding -fno-common -Wall -Wextra \
        -fno-builtin-printf -mcmodel=medany \
        -ffunction-sections -fdata-sections $INCLUDES"
LDFLAGS="$ARCH -nostartfiles -nostdlib -Wl,--gc-sections \
         -Wl,-T,bsp/five_sipp_es.ld -Wl,--no-warn-rwx-segments"
LIBS="-lgcc"

mkdir -p build

# ---- common sources ------------------------------------------------------
COMMON_C="$K/tasks.c $K/list.c $K/queue.c $K/timers.c \
          $K/portable/MemMang/heap_4.c $PORT/port.c \
          bsp/five_sipp_es_bsp.c"
COMMON_S="bsp/start.S $PORT/portASM.S"
APP_C="app/main.c"

build_one() {  # <suffix> <extra-cflags>
  local suffix="$1" extra="$2"
  local elf="build/freertos${suffix}.elf"
  local bin="build/freertos${suffix}.bin"
  local hex="build/freertos${suffix}.hex"
  echo "==== building freertos${suffix} (${extra:-default}) ===="
  "$CC" $CFLAGS $extra $COMMON_C $COMMON_S $APP_C $LDFLAGS $LIBS -o "$elf"
  "$OBJCOPY" -O binary "$elf" "$bin"
  python bin2hex.py "$bin" "$hex"
  "$SIZE" "$elf"
  "$OBJDUMP" -d "$elf" > "build/freertos${suffix}.dis" 2>/dev/null || true
}

# positive: preemptive tick
build_one ""        ""
# negative control: never arm the tick (vPortSetupTimerInterrupt made a no-op)
build_one "_notick" "-DDEMO_NO_TICK"

echo "[build_rtos] OK"
