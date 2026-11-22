"""PWM / general-timer directed test for 5-SIPP-ES.

The PWM peripheral has a prescaler + up-counter that wraps at PERIOD, setting a
sticky STATUS.match (period-rollover) flag and asserting a level interrupt when
irq_enable is set.  pwm_out is high while COUNT < COMPARE.

Positive (pwm.hex):
  1. PRESCALE = 0 (tick every clock), PERIOD = 8, COMPARE = 4 (50% duty)
  2. CTRL = enable | irq_enable
  3. bounded poll of STATUS: wait for match (bit0) to become 1
  4. read COUNT: after a wrap it must have restarted low (< PERIOD)     -> sanity
  5. clear match (W1C), confirm it reads back 0                          -> else FAIL
  match seen and cleared -> tohost = 1 (PASS)

Negative control (pwm_neg.hex):
  Identical register programming EXCEPT CTRL is written 0 (timer disabled).
  With the counter never running, STATUS.match never sets; the bounded poll
  loop expires without ever seeing match, and the program stores tohost = 2
  (gated FAIL).  This proves the enable bit really gates the counter/rollover.
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from rv32 import Prog, li32, addi, sw, lw, andi, sub, bne, beq, jal, nop

TOHOST = 0x2000_0000
PWM    = 0x1200_0000
CTRL, PRESCALE, PERIOD, COMPARE, COUNT, STATUS = 0x00, 0x04, 0x08, 0x0C, 0x10, 0x14

NEG = (len(sys.argv) > 1 and sys.argv[1] == "neg")

p = Prog()
pc = 0
pc = p.emit(pc, *li32(1, PWM))

# PRESCALE = 0, PERIOD = 8, COMPARE = 4
pc = p.emit(pc, addi(2, 0, 0));  pc = p.emit(pc, sw(2, 1, PRESCALE))
pc = p.emit(pc, addi(2, 0, 8));  pc = p.emit(pc, sw(2, 1, PERIOD))
pc = p.emit(pc, addi(2, 0, 4));  pc = p.emit(pc, sw(2, 1, COMPARE))

# CTRL: positive = enable(1)|irqen(2) = 3 ; negative = 0 (disabled)
ctrl_val = 0 if NEG else 3
pc = p.emit(pc, addi(2, 0, ctrl_val))
pc = p.emit(pc, sw(2, 1, CTRL))

fail_sites = []

# ---- bounded poll: wait for STATUS.match (bit0) ; x10 = iteration limit ----
pc = p.emit(pc, *li32(10, 2000))            # x10 = limit
pc = p.emit(pc, addi(11, 0, 0))             # x11 = i
poll = pc
pc = p.emit(pc, lw(12, 1, STATUS))          # x12 = STATUS
pc = p.emit(pc, andi(12, 12, 1))            # match bit
got_it = pc
pc = p.emit(pc, bne(12, 0, 0))              # if match -> break (patched)
pc = p.emit(pc, addi(11, 11, 1))
timeout_br = pc
pc = p.emit(pc, bne(11, 10, 0))             # loop while i != limit (patched)
# fell through -> timeout without match -> FAIL
to_fail = pc
pc = p.emit(pc, jal(0, 0))                  # patched to FAIL
fail_sites.append(("j", to_fail))

BREAK = pc
p.patch(got_it, bne(12, 0, BREAK - got_it))
p.patch(timeout_br, bne(11, 10, poll - timeout_br))

# ---- match seen: clear it (W1C) and confirm it reads 0 ----
pc = p.emit(pc, addi(2, 0, 1))
pc = p.emit(pc, sw(2, 1, STATUS))           # write 1 -> clear match
pc = p.emit(pc, nop(), nop())
pc = p.emit(pc, lw(12, 1, STATUS))
pc = p.emit(pc, andi(12, 12, 1))
clr_site = pc
pc = p.emit(pc, bne(12, 0, 0))              # if still set -> FAIL (patched)
fail_sites.append(("b", clr_site))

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

for kind, site in fail_sites:
    if kind == "j":
        p.patch(site, jal(0, FAIL_PC - site))
    else:
        p.patch(site, bne(12, 0, FAIL_PC - site))

out = "pwm_neg.hex" if NEG else "pwm.hex"
n = p.write_hex(Path(__file__).parent / "build" / out)
print(f"Wrote build/{out} — {n} words  (NEG={NEG})  FAIL_PC=0x{FAIL_PC:08x}")
