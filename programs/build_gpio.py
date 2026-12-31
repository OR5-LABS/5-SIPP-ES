"""GPIO directed test for 5-SIPP-ES (loopback: gpio_out -> gpio_in in the testbench).

Positive (gpio.hex):
  1. DIR = 0xFF (all pins outputs)
  2. OUT = 0xA5 ; read IN, expect 0xA5 (loopback)          -> else FAIL
  3. SET 0x18   (OUT |= 0x18 -> 0xBD) ; read IN == 0xBD     -> else FAIL
  4. CLR 0x05   (OUT &= ~0x05 -> 0xB8) ; read IN == 0xB8    -> else FAIL
  5. TGL 0xFF   (OUT ^= 0xFF -> 0x47) ; read IN == 0x47     -> else FAIL
  all pass -> tohost = 1 (PASS)

Negative control (gpio_neg.hex):
  DIR = 0x00 (all pins inputs).  OUT = 0xA5 but because no bit is an output the
  driven value (out_r & dir_r) is 0, so the loopback IN reads 0x00, NOT 0xA5.
  The program checks for 0xA5 and, not seeing it, stores tohost = 2 (gated
  FAIL).  This proves DIR really gates the output drivers.
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from rv32 import Prog, li32, addi, sw, lw, sub, bne, jal, nop

TOHOST = 0x2000_0000
GPIO   = 0x1100_0000
OUT, IN, DIR, SET, CLR, TGL = 0x00, 0x04, 0x08, 0x0C, 0x10, 0x14

NEG = (len(sys.argv) > 1 and sys.argv[1] == "neg")

p = Prog()
pc = 0
# x1 = GPIO base
pc = p.emit(pc, *li32(1, GPIO))

# ---- DIR ----
dir_val = 0x00 if NEG else 0xFF
pc = p.emit(pc, addi(2, 0, dir_val))
pc = p.emit(pc, sw(2, 1, DIR))

fail_sites = []

def check(pc, out_reg_val, expect):
    """emit: settle (out_r update + 2-flop input sync), read IN, compare."""
    global fail_sites
    pc = p.emit(pc, nop(), nop(), nop(), nop())  # let out_r -> loopback -> IN sync settle
    pc = p.emit(pc, lw(4, 1, IN))            # x4 = IN
    pc = p.emit(pc, *li32(5, expect))        # x5 = expected
    pc = p.emit(pc, sub(6, 4, 5))
    site = pc
    pc = p.emit(pc, bne(6, 0, 0))            # patched to FAIL
    fail_sites.append(site)
    return pc

# ---- OUT = 0xA5 ; expect IN == 0xA5 ----
pc = p.emit(pc, addi(3, 0, 0xA5))           # x3 = 0xA5 (fits imm12)
pc = p.emit(pc, sw(3, 1, OUT))
pc = check(pc, 0xA5, 0xA5)

# ---- SET 0x18 -> 0xBD ----
pc = p.emit(pc, addi(3, 0, 0x18))
pc = p.emit(pc, sw(3, 1, SET))
pc = check(pc, 0xBD, 0xBD)

# ---- CLR 0x05 -> 0xB8 ----
pc = p.emit(pc, addi(3, 0, 0x05))
pc = p.emit(pc, sw(3, 1, CLR))
pc = check(pc, 0xB8, 0xB8)

# ---- TGL 0xFF -> 0x47 ----
pc = p.emit(pc, addi(3, 0, 0xFF))
pc = p.emit(pc, sw(3, 1, TGL))
pc = check(pc, 0x47, 0x47)

# ---- PASS ----
pc = p.emit(pc, *li32(16, TOHOST))
pc = p.emit(pc, addi(17, 0, 1))
pc = p.emit(pc, sw(17, 16, 0))
pc = p.emit(pc, jal(0, 0))                  # spin

# ---- FAIL ----
FAIL_PC = pc
pc = p.emit(pc, *li32(16, TOHOST))
pc = p.emit(pc, addi(17, 0, 2))
pc = p.emit(pc, sw(17, 16, 0))
pc = p.emit(pc, jal(0, 0))

for site in fail_sites:
    p.patch(site, bne(6, 0, FAIL_PC - site))

out = "gpio_neg.hex" if NEG else "gpio.hex"
n = p.write_hex(Path(__file__).parent / "build" / out)
print(f"Wrote build/{out} — {n} words  (NEG={NEG})  FAIL_PC=0x{FAIL_PC:08x}")
