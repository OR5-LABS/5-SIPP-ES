#!/usr/bin/env bash
# ============================================================================
# Build & run 5-SIPP-ES (RV32IMAC) under Verilator.
#   Usage: ./build.sh [sim|arch|arch-sim|clean]
#
# Default run compiles the SoC once, then runs the full self-checking gate:
#   1. base smoke            expect tohost == 1 (PASS)
#   2. timer-IRQ / WFI       expect tohost == 1 (PASS)      programs/build_irq.py
#   3. timer-IRQ neg-control expect tohost == 2 (gated FAIL sentinel)
#   4. PLIC external IRQ     expect tohost == 1 (PASS)      programs/build_plic.py
#   5. PLIC neg-control      expect tohost == 2 (gated FAIL sentinel)
#   6. CLIC vec+preempt      expect tohost == 1 (PASS)      programs/build_clic.py
#         hardware-vectored dispatch via mtvt table + level-based preemption
#         (low ISR is preempted by a higher-level ISR, both unwind correctly)
#   7. CLIC neg level-gate   expect tohost == 2 (gated: a lower level raised
#         inside a higher handler must NOT preempt)
#   8. CLIC neg enable-gate  expect tohost == 2 (gated: clicintie unset -> no
#         dispatch; identical to test 6 except the enable is never written)
#   9. GPIO out/in/set/clr   expect 1  (loopback out->in; SET/CLR/TGL atomics)
#  10. GPIO neg dir-gate     expect 2  (DIR=0 -> outputs don't drive -> IN!=OUT)
#  11. PWM timer periodic    expect 1  (prescaler+period wrap sets match/irq)
#  12. PWM neg en-gate       expect 2  (enable=0 -> counter idle -> no rollover)
#  13. WDT kick/timeout      expect 1  (kicked stays quiet; un-kicked fires)
#  14. WDT neg fires         expect 2  (no kick -> watchdog really fires)
#  15. SPI loopback byte     expect 1  (MOSI->MISO loopback: RXDATA==TXDATA)
#  16. SPI neg en-gate       expect 2  (enable=0 -> no transfer -> RX mismatch)
#
# Each program writes the standard riscv-tests tohost handshake at 0x2000_0000:
# value 1 = internal PASS, value 2 = internal FAIL.
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

PYTHON="${PYTHON:-python3}"

if [[ "${1:-sim}" == "clean" ]]; then
  rm -rf sim programs/build *.vcd build/isa-* build/arch-test arch-test/build
  echo Cleaned
  exit 0
fi

mkdir -p sim programs/build

if [[ "${1:-sim}" == "arch-sim" || "${1:-sim}" == "arch" ]]; then
  # Official riscv-arch-test (v2.7.4) compliance: I / M / C / privilege / Zifencei.
  # (The Zcb-only flow is run_arch_test.sh.)
  echo "Building 5-SIPP-ES RISC-V Architectural Test simulator..."
  verilator --binary -j 0 \
    -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNOPTFLAT -Wno-LATCH -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN \
    -Irtl/core -Irtl/soc \
    rtl/core/five_sipp_es_pkg.sv rtl/core/five_sipp_es_alu.sv rtl/core/five_sipp_es_regfile.sv \
    rtl/core/five_sipp_es_decode.sv rtl/core/five_sipp_es_compress.sv rtl/core/five_sipp_es_hazard.sv \
    rtl/core/five_sipp_es_pmp.sv rtl/core/five_sipp_es_csr.sv rtl/core/five_sipp_es_core.sv \
    tb/tb_five_sipp_es_arch.sv \
    --top-module tb_five_sipp_es_arch --prefix Vtb_five_sipp_es_arch \
    -Mdir sim/arch_obj -o tb_five_sipp_es_arch
  cp sim/arch_obj/tb_five_sipp_es_arch sim/tb_five_sipp_es_arch
  if [[ "${1}" == "arch" ]]; then
    echo "Running RISC-V Architectural Compliance Test suite..."
    "$PYTHON" arch-test/run_arch_test.py
    exit $?
  fi
  exit 0
fi


# ---- assemble all test images --------------------------------------------
"$PYTHON" programs/build_smoke.py
"$PYTHON" programs/build_irq.py  pos
"$PYTHON" programs/build_irq.py  neg
"$PYTHON" programs/build_plic.py pos
"$PYTHON" programs/build_plic.py neg
"$PYTHON" programs/build_clic.py pos
"$PYTHON" programs/build_clic.py nopre
"$PYTHON" programs/build_clic.py noen
"$PYTHON" programs/build_gpio.py pos
"$PYTHON" programs/build_gpio.py neg
"$PYTHON" programs/build_pwm.py  pos
"$PYTHON" programs/build_pwm.py  neg
"$PYTHON" programs/build_wdt.py  pos
"$PYTHON" programs/build_wdt.py  neg
"$PYTHON" programs/build_spi.py  pos
"$PYTHON" programs/build_spi.py  neg

# ---- compile the SoC + testbench once with Verilator ---------------------
if [ ! -f sim/tb_five_sipp_es ] || [ -n "$(find rtl/ tb/ -newer sim/tb_five_sipp_es 2>/dev/null)" ]; then
  verilator --binary -j 0 \
    -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNOPTFLAT -Wno-LATCH -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN \
    -Irtl/core -Irtl/soc \
    rtl/core/five_sipp_es_pkg.sv \
    rtl/core/five_sipp_es_alu.sv \
    rtl/core/five_sipp_es_regfile.sv \
    rtl/core/five_sipp_es_decode.sv \
    rtl/core/five_sipp_es_compress.sv \
    rtl/core/five_sipp_es_hazard.sv \
    rtl/core/five_sipp_es_pmp.sv \
    rtl/core/five_sipp_es_csr.sv \
    rtl/core/five_sipp_es_core.sv \
    rtl/soc/five_sipp_es_bram.sv \
    rtl/soc/five_sipp_es_uart.sv \
    rtl/soc/five_sipp_es_clint.sv \
    rtl/soc/five_sipp_es_plic.sv \
    rtl/soc/five_sipp_es_clic.sv \
    rtl/soc/five_sipp_es_keccak.sv \
    rtl/soc/five_sipp_es_trng.sv \
    rtl/soc/five_sipp_es_gpio.sv \
    rtl/soc/five_sipp_es_pwm.sv \
    rtl/soc/five_sipp_es_wdt.sv \
    rtl/soc/five_sipp_es_spi.sv \
    rtl/soc/five_sipp_es_soc.sv \
    rtl/core/five_sipp_es_assertions.sv \
    tb/tb_five_sipp_es.sv \
    --top-module tb_five_sipp_es \
    --prefix Vtb_five_sipp_es \
    -Mdir sim \
    -o tb_five_sipp_es
fi

# ---- run one image, check its tohost sentinel ----------------------------
FAILS=0
run_test() {
  local label="$1" hex="$2" want="$3"
  local log got
  log="$(./sim/tb_five_sipp_es +IMEM="$hex" +NOVCD 2>&1 || true)"
  got="$(printf '%s\n' "$log" | sed -n 's/.*tohost write: 0x\([0-9a-fA-F]*\).*/\1/p' | head -1)"
  if [[ -z "$got" ]]; then
    echo "[GATE] $label : FAIL (no tohost handshake — timeout/halt)"
    FAILS=$((FAILS+1)); return
  fi
  local err
  err="$(printf '%s\n' "$log" | grep -m1 '^ERROR' || true)"
  if [[ -n "$err" ]]; then
    echo "[GATE] $label : FAIL (assertion: $err)"
    FAILS=$((FAILS+1)); return
  fi
  local gotd=$((16#$got))
  if [[ "$gotd" == "$want" ]]; then
    echo "[GATE] $label : PASS (tohost=$gotd, expected $want)"
  else
    echo "[GATE] $label : FAIL (tohost=$gotd, expected $want)"
    FAILS=$((FAILS+1))
  fi
}

echo "==================== 5-SIPP-ES default gate ===================="
run_test "smoke              " programs/build/smoke.hex    1
run_test "timer-IRQ/WFI      " programs/build/irq.hex      1
run_test "timer-IRQ neg-gate " programs/build/irq_neg.hex  2
run_test "PLIC ext-IRQ       " programs/build/plic.hex     1
run_test "PLIC neg-gate      " programs/build/plic_neg.hex 2
run_test "CLIC vec+preempt   " programs/build/clic.hex       1
run_test "CLIC neg level-gate" programs/build/clic_nopre.hex 2
run_test "CLIC neg en-gate   " programs/build/clic_noen.hex  2
run_test "GPIO out/in/set/clr" programs/build/gpio.hex       1
run_test "GPIO neg dir-gate  " programs/build/gpio_neg.hex   2
run_test "PWM timer periodic " programs/build/pwm.hex        1
run_test "PWM neg en-gate    " programs/build/pwm_neg.hex    2
run_test "WDT kick/timeout   " programs/build/wdt.hex        1
run_test "WDT neg fires      " programs/build/wdt_neg.hex    2
run_test "SPI loopback byte  " programs/build/spi.hex        1
run_test "SPI neg en-gate    " programs/build/spi_neg.hex    2
echo "==========================================================="

if [[ "$FAILS" -ne 0 ]]; then
  echo "[GATE] RESULT: FAIL ($FAILS test(s) failed)"
  exit 1
fi
echo "[GATE] RESULT: ALL PASS"
