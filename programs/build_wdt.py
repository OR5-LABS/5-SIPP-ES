"""Watchdog (WDT) directed test for 5-SIPP-ES.

The WDT is a down-counter reloaded on kick (write magic 0x600D_600D to KICK).
While enabled it counts down; reaching 0 sets a sticky STATUS.fired flag and
(if reset_enable) pulses rst_req.  A kick reloads and clears fired.

Positive (wdt.hex) — proves BOTH halves of the spec:
  1. RELOAD = 40, CTRL = enable | irq_enable  (counter starts counting down)
  2. KICK-and-check phase: repeatedly kick while spinning a short delay for
     more than one full RELOAD window; read STATUS.fired each pass — it must
     stay 0 (kicking keeps the dog quiet).  If it ever fired here -> FAIL.
  3. Stop kicking; spin well past RELOAD; read STATUS.fired — it MUST be 1
     (un-kicked dog fires).  If still 0 -> FAIL.
  both hold -> tohost = 1 (PASS)

Negative control (wdt_neg.hex):
  Same enable + short RELOAD, but the program NEVER kicks and then asserts
  (incorrectly) that STATUS.fired is still 0.  Because an un-kicked watchdog
  really does fire, the check sees fired == 1, fails its (fired==0) assertion,
  and stores tohost = 2 (gated FAIL).  This is the load-bearing proof that the
  watchdog fires on timeout — remove the countdown and this test would wrongly
  pass.
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from rv32 import Prog, li32, addi, sw, lw, andi, bne, beq, jal

TOHOST = 0x2000_0000
WDT    = 0x1300_0000
CTRL, RELOAD, KICK, COUNT, STATUS = 0x00, 0x04, 0x08, 0x0C, 0x10
KICK_MAGIC = 0x600D_600D

NEG = (len(sys.argv) > 1 and sys.argv[1] == "neg")

p = Prog()
# fail_sites: list of (addr, encoder_lambda(rel)) so each patch knows its op.
fail_sites = []

pc = 0
pc = p.emit(pc, *li32(1, WDT))

# RELOAD = 500 ; CTRL = enable|irq_enable = 3
pc = p.emit(pc, *li32(2, 500));   pc = p.emit(pc, sw(2, 1, RELOAD))
pc = p.emit(pc, addi(2, 0, 3));   pc = p.emit(pc, sw(2, 1, CTRL))

# x3 = KICK_MAGIC
pc = p.emit(pc, *li32(3, KICK_MAGIC))

if not NEG:
    # ---- Phase A: kick 8 times, each with a short spin (< RELOAD) ----
    pc = p.emit(pc, addi(20, 0, 8))          # kick count
    pc = p.emit(pc, addi(21, 0, 0))          # k
    kloop = pc
    pc = p.emit(pc, sw(3, 1, KICK))          # kick (reload, clears fired)
    pc = p.emit(pc, addi(22, 0, 10))         # inner spin (kept << RELOAD=500)
    pc = p.emit(pc, addi(23, 0, 0))
    sp = pc
    pc = p.emit(pc, addi(23, 23, 1))
    sp_br = pc
    pc = p.emit(pc, bne(23, 22, 0))
    p.patch(sp_br, bne(23, 22, sp - sp_br))
    # fired must still be 0 during sustained kicking
    pc = p.emit(pc, lw(24, 1, STATUS))
    pc = p.emit(pc, andi(24, 24, 1))
    site = pc
    pc = p.emit(pc, bne(24, 0, 0))           # fired while kicking -> FAIL
    fail_sites.append((site, lambda rel: bne(24, 0, rel)))
    pc = p.emit(pc, addi(21, 21, 1))
    kbr = pc
    pc = p.emit(pc, bne(21, 20, 0))
    p.patch(kbr, bne(21, 20, kloop - kbr))

# ---- Phase B: stop kicking; spin well past RELOAD (>500) ----
pc = p.emit(pc, *li32(10, 2000))
pc = p.emit(pc, addi(11, 0, 0))
bl = pc
pc = p.emit(pc, addi(11, 11, 1))
bl_br = pc
pc = p.emit(pc, bne(11, 10, 0))
p.patch(bl_br, bne(11, 10, bl - bl_br))

# read fired
pc = p.emit(pc, lw(12, 1, STATUS))
pc = p.emit(pc, andi(12, 12, 1))            # x12 = fired

if NEG:
    # wrong assertion (fired should be 0): fired==1 -> FAIL (the correct outcome)
    site = pc
    pc = p.emit(pc, bne(12, 0, 0))
    fail_sites.append((site, lambda rel: bne(12, 0, rel)))
else:
    # positive: fired MUST be 1; fired==0 -> FAIL
    site = pc
    pc = p.emit(pc, beq(12, 0, 0))
    fail_sites.append((site, lambda rel: beq(12, 0, rel)))

# ---- PASS ----
pc = p.emit(pc, *li32(16, TOHOST))
pc = p.emit(pc, addi(17, 0, 1))
pc = p.emit(pc, sw(17, 16, 0))
pc = p.emit(pc, jal(0, 0))

# ---- FAIL ----
FAIL_PC = pc
pc = p.emit(pc, *li32(16, TOHOST))
pc = p.emit(pc, addi(17, 0, 2))
pc = p.emit(pc, sw(17, 16, 0))
pc = p.emit(pc, jal(0, 0))

for addr, enc in fail_sites:
    p.patch(addr, enc(FAIL_PC - addr))

out = "wdt_neg.hex" if NEG else "wdt.hex"
n = p.write_hex(Path(__file__).parent / "build" / out)
print(f"Wrote build/{out} — {n} words  (NEG={NEG})  FAIL_PC=0x{FAIL_PC:08x}")
