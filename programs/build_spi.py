"""SPI-master loopback directed test for 5-SIPP-ES.

The testbench ties spi_mosi -> spi_miso, so a byte clocked out MOSI is shifted back in
on MISO: RXDATA should equal the transmitted byte.

Positive (spi.hex):
  1. CTRL = enable | (div=2 << 8)  -> SPI on, SCK half-period = 2 clocks
  2. for each test byte B in {0xA5, 0x3C}:
       - write B to TXDATA (starts transfer)
       - bounded poll STATUS until busy(bit0)==0 and done(bit1)==1
       - read RXDATA; expect == B (loopback)                  -> else FAIL
  all match -> tohost = 1 (PASS)

Negative control (spi_neg.hex):
  Identical byte but CTRL is written with enable=0 (SPI disabled).  A write to
  TXDATA is then ignored (the engine only starts when enabled), so no transfer
  runs: busy never asserts, RXDATA stays 0, which != the sent byte.  A bounded
  poll for done times out and the program stores tohost = 2 (gated FAIL),
  proving the enable bit really gates the shift engine.
"""

import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
from rv32 import Prog, li32, addi, sw, lw, andi, sub, bne, beq, jal, nop

TOHOST = 0x2000_0000
SPI    = 0x1400_0000
CTRL, TXDATA, STATUS, CS = 0x00, 0x04, 0x08, 0x0C

NEG = (len(sys.argv) > 1 and sys.argv[1] == "neg")

p = Prog()
fail_sites = []   # (addr, encoder(rel))
pc = 0
pc = p.emit(pc, *li32(1, SPI))

# CTRL: enable bit0 (0 in NEG), div=2 in bits[15:8] -> (2<<8)|en
ctrl_val = (2 << 8) | (0 if NEG else 1)
pc = p.emit(pc, *li32(2, ctrl_val))
pc = p.emit(pc, sw(2, 1, CTRL))

def do_byte(pc, byte):
    global fail_sites
    # start transfer
    pc = p.emit(pc, addi(3, 0, byte))
    pc = p.emit(pc, sw(3, 1, TXDATA))
    # bounded poll: wait for done (bit1) ; limit in x10
    pc = p.emit(pc, *li32(10, 3000))
    pc = p.emit(pc, addi(11, 0, 0))
    poll = pc
    pc = p.emit(pc, lw(12, 1, STATUS))
    pc = p.emit(pc, andi(13, 12, 2))         # done bit
    brk = pc
    pc = p.emit(pc, bne(13, 0, 0))           # done -> break (patched)
    pc = p.emit(pc, addi(11, 11, 1))
    lbr = pc
    pc = p.emit(pc, bne(11, 10, 0))          # loop while i != limit
    p.patch(lbr, bne(11, 10, poll - lbr))
    # timeout fallthrough -> FAIL
    tsite = pc
    pc = p.emit(pc, jal(0, 0))
    fail_sites.append((tsite, lambda rel: jal(0, rel)))
    BRK = pc
    p.patch(brk, bne(13, 0, BRK - brk))
    # read RXDATA, compare to byte
    pc = p.emit(pc, lw(14, 1, TXDATA))       # RXDATA shares 0x04 on read
    pc = p.emit(pc, andi(14, 14, 0xFF))
    pc = p.emit(pc, addi(15, 0, byte))
    pc = p.emit(pc, sub(16, 14, 15))
    csite = pc
    pc = p.emit(pc, bne(16, 0, 0))           # mismatch -> FAIL (patched)
    fail_sites.append((csite, lambda rel: bne(16, 0, rel)))
    return pc

pc = do_byte(pc, 0xA5)
pc = do_byte(pc, 0x3C)

# ---- PASS ----
pc = p.emit(pc, *li32(20, TOHOST))
pc = p.emit(pc, addi(21, 0, 1))
pc = p.emit(pc, sw(21, 20, 0))
pc = p.emit(pc, jal(0, 0))

# ---- FAIL ----
FAIL_PC = pc
pc = p.emit(pc, *li32(20, TOHOST))
pc = p.emit(pc, addi(21, 0, 2))
pc = p.emit(pc, sw(21, 20, 0))
pc = p.emit(pc, jal(0, 0))

for addr, enc in fail_sites:
    p.patch(addr, enc(FAIL_PC - addr))

out = "spi_neg.hex" if NEG else "spi.hex"
n = p.write_hex(Path(__file__).parent / "build" / out)
print(f"Wrote build/{out} — {n} words  (NEG={NEG})  FAIL_PC=0x{FAIL_PC:08x}")
