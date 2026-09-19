#!/usr/bin/env bash
# ============================================================================
# Build & run Vajra (RV32IMAC) under Icarus Verilog.
#   Usage: ./build.sh [sim|clean]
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
# value 1 = internal PASS, value 2 = internal FAIL.  For the two negative
# controls the *gated* outcome (value 2) is the expected/correct result — it
# proves the interrupt enable really gates the trap — so this script inverts
# the check for those cases.  Any deviation from the expected sentinel, a
# missing handshake (timeout/halt) or an assertion error fails the whole gate
# (exit 1).
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"

if [[ "${1:-sim}" == "clean" ]]; then rm -rf sim programs/build *.vcd; echo Cleaned; exit 0; fi
mkdir -p sim programs/build

# ---- assemble all test images --------------------------------------------
python programs/build_smoke.py
python programs/build_irq.py  pos
python programs/build_irq.py  neg
python programs/build_plic.py pos
python programs/build_plic.py neg
python programs/build_clic.py pos
python programs/build_clic.py nopre
python programs/build_clic.py noen
python programs/build_gpio.py pos
python programs/build_gpio.py neg
python programs/build_pwm.py  pos
python programs/build_pwm.py  neg
python programs/build_wdt.py  pos
python programs/build_wdt.py  neg
python programs/build_spi.py  pos
python programs/build_spi.py  neg

# ---- compile the SoC + testbench once ------------------------------------
"$IVL" -g2012 -I rtl/core -I rtl/soc -o sim/tb_vajra \
  rtl/core/vajra_pkg.sv rtl/core/vajra_alu.sv rtl/core/vajra_regfile.sv \
  rtl/core/vajra_decode.sv rtl/core/vajra_compress.sv rtl/core/vajra_hazard.sv \
  rtl/core/vajra_pmp.sv rtl/core/vajra_csr.sv rtl/core/vajra_core.sv \
  rtl/soc/vajra_bram.sv rtl/soc/vajra_uart.sv rtl/soc/vajra_clint.sv \
  rtl/soc/vajra_plic.sv rtl/soc/vajra_clic.sv rtl/soc/vajra_keccak.sv rtl/soc/vajra_trng.sv \
  rtl/soc/vajra_gpio.sv rtl/soc/vajra_pwm.sv rtl/soc/vajra_wdt.sv rtl/soc/vajra_spi.sv \
  rtl/soc/vajra_soc.sv rtl/core/vajra_assertions.sv tb/tb_vajra.sv

# ---- run one image, check its tohost sentinel ----------------------------
# args: <label> <hexfile> <expected_tohost>
FAILS=0
run_test() {
  local label="$1" hex="$2" want="$3"
  local log got
  log="$("$VVP" sim/tb_vajra +IMEM="$hex" 2>&1 || true)"
  got="$(printf '%s\n' "$log" | sed -n 's/.*tohost write: 0x\([0-9a-fA-F]*\).*/\1/p' | head -1)"
  if [[ -z "$got" ]]; then
    echo "[GATE] $label : FAIL (no tohost handshake — timeout/halt)"
    FAILS=$((FAILS+1)); return
  fi
  # A protocol assertion (rtl/core/vajra_assertions.sv, $error -> "ERROR:")
  # fails the test even when the tohost sentinel is right.
  local err
  err="$(printf '%s\n' "$log" | grep -m1 '^ERROR' || true)"
  if [[ -n "$err" ]]; then
    echo "[GATE] $label : FAIL (assertion: $err)"
    FAILS=$((FAILS+1)); return
  fi
  # normalise to decimal for compare
  local gotd=$((16#$got))
  if [[ "$gotd" == "$want" ]]; then
    echo "[GATE] $label : PASS (tohost=$gotd, expected $want)"
  else
    echo "[GATE] $label : FAIL (tohost=$gotd, expected $want)"
    FAILS=$((FAILS+1))
  fi
}

echo "==================== Vajra default gate ===================="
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
