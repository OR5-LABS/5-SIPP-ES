"""Hand-assemble an RV32IMAC timer-interrupt + WFI test for 5-SIPP-ES.

Positive test (default, writes irq.hex):
  1. mtvec  = HANDLER
  2. enable mstatus.MIE (bit 3) and mie.MTIE (bit 7)
  3. clear a DRAM sentinel word to 0
  4. read mtime, program mtimecmp a few hundred cycles ahead
  5. WFI  -> core parks (low-power) until the timer interrupt fires
  6. timer ISR: verify mcause == 0x80000007, write MAGIC to sentinel,
     disarm the timer (mtimecmp = ~0), advance mepc past the WFI, mret
  7. main reloads the sentinel; if == MAGIC -> store PASS(1) to tohost,
     else store FAIL(2).

Negative control (arg "neg", writes irq_neg.hex):
  Identical setup but mie.MTIE is NEVER set (interrupt gated off).  Instead of
  WFI (which would park forever with no enabled interrupt), a bounded delay loop
  runs well past mtimecmp.  Because the timer interrupt is gated, the ISR never
  runs, the sentinel stays 0, and main deliberately stores FAIL(2).  This proves
  the interrupt is really gated by mie.MTIE.

Layout: main at 0x0, handler at 0x400.  DRAM at 0x80000000, CLINT at 0x02000000.
"""

import sys
from pathlib import Path

# ---------- RV32 encoders ----------------------------------------------------
def _u32(x): return x & 0xFFFFFFFF
def _imm12(x): return x & 0xFFF

def R(f7, rs2, rs1, f3, rd, op):
    return _u32((f7<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op)
def I(imm, rs1, f3, rd, op):
    return _u32((_imm12(imm)<<20)|(rs1<<15)|(f3<<12)|(rd<<7)|op)
def S(imm, rs2, rs1, f3, op):
    imm &= 0xFFF
    return _u32(((imm>>5)<<25)|(rs2<<20)|(rs1<<15)|(f3<<12)|((imm&0x1F)<<7)|op)
def B(imm, rs2, rs1, f3, op):
    imm &= 0x1FFE
    return _u32(((imm>>12&1)<<31)|(((imm>>5)&0x3F)<<25)|(rs2<<20)|(rs1<<15)|
                (f3<<12)|(((imm>>1)&0xF)<<8)|(((imm>>11)&1)<<7)|op)
def U(imm, rd, op): return _u32((imm & 0xFFFFF000)|(rd<<7)|op)
def J(imm, rd, op):
    imm &= 0x1FFFFE
    return _u32(((imm>>20&1)<<31)|(((imm>>1)&0x3FF)<<21)|(((imm>>11)&1)<<20)|
                (((imm>>12)&0xFF)<<12)|(rd<<7)|op)

def addi(rd,rs1,imm): return I(imm,rs1,0b000,rd,0b0010011)
def add (rd,rs1,rs2): return R(0,rs2,rs1,0b000,rd,0b0110011)
def sub (rd,rs1,rs2): return R(0b0100000,rs2,rs1,0b000,rd,0b0110011)
def lui (rd,imm):     return U(imm,rd,0b0110111)
def lw  (rd,rs1,imm): return I(imm,rs1,0b010,rd,0b0000011)
def sw  (rs2,rs1,imm):return S(imm,rs2,rs1,0b010,0b0100011)
def beq (rs1,rs2,imm):return B(imm,rs2,rs1,0b000,0b1100011)
def bne (rs1,rs2,imm):return B(imm,rs2,rs1,0b001,0b1100011)
def jal (rd,imm):     return J(imm,rd,0b1101111)
def csrrw(rd,csr,rs1):return I(csr,rs1,0b001,rd,0b1110011)
def csrrs(rd,csr,rs1):return I(csr,rs1,0b010,rd,0b1110011)
def csrrsi(rd,csr,imm):return I(csr,imm&0x1F,0b110,rd,0b1110011)
def mret():           return I(0x302,0,0b000,0,0b1110011)
def wfi():            return I(0x105,0,0b000,0,0b1110011)
def nop():            return addi(0,0,0)

def li32(rd, imm32):
    imm32 &= 0xFFFFFFFF
    lo = imm32 & 0xFFF
    hi = (imm32 - (lo if lo < 0x800 else lo - 0x1000)) & 0xFFFFFFFF
    lo_s = lo if lo < 0x800 else lo - 0x1000
    return [lui(rd, hi), addi(rd, rd, lo_s)]

# ---------- CSR / mem constants ----------------------------------------------
MSTATUS  = 0x300
MIE      = 0x304
MTVEC    = 0x305
MEPC     = 0x341
MCAUSE   = 0x342

TOHOST   = 0x20000000
DMEM     = 0x80000000
SENTINEL = 0x80000010          # DRAM word the ISR sets
MAGIC    = 0x600DF00D
CLINT_MTIMECMP = 0x02004000
CLINT_MTIME    = 0x0200BFF8    # low word
HANDLER  = 0x400
CAUSE_MTIMER = 0x80000007

MODE = sys.argv[1] if len(sys.argv) > 1 else "pos"
NEG    = (MODE == "neg")     # delay loop, MTIE OFF  -> expect FAIL (gated)
ARMED  = (MODE == "armed")   # delay loop, MTIE ON   -> expect PASS (isolates gate)
DELAYLOOP = NEG or ARMED     # both use the bounded loop instead of WFI

prog = {}
def emit(addr, *ins):
    for i in ins:
        prog[addr] = i
        addr += 4
    return addr

# ============================ MAIN at 0x0 ===================================
pc = 0
# mtvec = HANDLER
pc = emit(pc, *li32(5, HANDLER))
pc = emit(pc, csrrw(0, MTVEC, 5))

# clear sentinel = 0
pc = emit(pc, *li32(6, SENTINEL))
pc = emit(pc, sw(0, 6, 0))                     # mem[SENTINEL] = 0

# program mtimecmp = mtime + DELTA  (few hundred cycles ahead)
DELTA = 300
pc = emit(pc, *li32(7, CLINT_MTIME))           # x7 = &mtime.lo
pc = emit(pc, lw(8, 7, 0))                      # x8 = mtime.lo
pc = emit(pc, addi(8, 8, DELTA))                # x8 += DELTA
pc = emit(pc, *li32(9, CLINT_MTIMECMP))        # x9 = &mtimecmp.lo
pc = emit(pc, sw(0, 9, 4))                      # mtimecmp.hi = 0 (avoid spurious hi match)
pc = emit(pc, sw(8, 9, 0))                      # mtimecmp.lo = mtime+DELTA

# enable mstatus.MIE (bit 3)
pc = emit(pc, csrrsi(0, MSTATUS, 0x8))          # set MIE

# enable mie.MTIE (bit 7 = 0x80) UNLESS this is the gated negative control.
if not NEG:
    pc = emit(pc, addi(10, 0, 0x80))
    pc = emit(pc, csrrs(0, MIE, 10))            # mie.MTIE = 1

if not DELAYLOOP:
    # WFI: park (low-power) until timer fires
    pc = emit(pc, wfi())
else:
    # Bounded delay loop (runs well past mtimecmp) instead of WFI.
    #   NEG   : MTIE OFF -> interrupt gated -> ISR never runs -> FAIL
    #   ARMED : MTIE ON  -> interrupt fires mid-loop -> ISR runs -> PASS
    pc = emit(pc, addi(11, 0, 0))               # x11 = counter
    pc = emit(pc, *li32(12, 4000))              # x12 = limit
    loop_pc = pc
    pc = emit(pc, addi(11, 11, 1))              # counter++
    br_at = pc
    pc = emit(pc, bne(11, 12, 0))               # patched below
    prog[br_at] = bne(11, 12, loop_pc - br_at)

# ---- after wake / after delay: check sentinel ----
pc = emit(pc, *li32(6, SENTINEL))
pc = emit(pc, lw(13, 6, 0))                     # x13 = mem[SENTINEL]
pc = emit(pc, *li32(14, MAGIC))                 # x14 = MAGIC
pc = emit(pc, sub(15, 13, 14))                  # x15 = 0 iff sentinel==MAGIC
# if x15 != 0 -> FAIL
bne_fail = pc
pc = emit(pc, bne(15, 0, 0))                    # patched to FAIL

# PASS: tohost = 1
pc = emit(pc, *li32(16, TOHOST))
pc = emit(pc, addi(17, 0, 1))
pc = emit(pc, sw(17, 16, 0))
pass_spin = pc
pc = emit(pc, jal(0, 0))

# FAIL: tohost = 2
FAIL_PC = pc
pc = emit(pc, *li32(16, TOHOST))
pc = emit(pc, addi(17, 0, 2))
pc = emit(pc, sw(17, 16, 0))
pc = emit(pc, jal(0, 0))

prog[bne_fail] = bne(15, 0, FAIL_PC - bne_fail)

# ============================ HANDLER at 0x400 ==============================
# Verify mcause == 0x80000007 (M timer).  Set sentinel = MAGIC, disarm timer,
# advance mepc past WFI, mret.
hc = HANDLER
hc = emit(hc, csrrs(31, MCAUSE, 0))             # x31 = mcause
hc = emit(hc, *li32(30, CAUSE_MTIMER))          # x30 = 0x80000007
# if mcause != expected -> skip setting sentinel (leave unset -> main FAILs)
skip_at = hc
hc = emit(hc, bne(31, 30, 0))                   # patched to SKIP

# sentinel = MAGIC
hc = emit(hc, *li32(28, SENTINEL))
hc = emit(hc, *li32(29, MAGIC))
hc = emit(hc, sw(29, 28, 0))

# disarm: mtimecmp = 0xFFFFFFFF_FFFFFFFF
hc = emit(hc, *li32(27, CLINT_MTIMECMP))
hc = emit(hc, addi(26, 0, -1))                  # x26 = 0xFFFFFFFF
hc = emit(hc, sw(26, 27, 4))                    # hi = ~0
hc = emit(hc, sw(26, 27, 0))                    # lo = ~0

SKIP_PC = hc
# advance mepc past WFI (mepc += 4), mret
hc = emit(hc, csrrs(25, MEPC, 0))               # x25 = mepc
hc = emit(hc, addi(25, 25, 4))                  # x25 += 4
hc = emit(hc, csrrw(0, MEPC, 25))               # mepc = x25
hc = emit(hc, mret())

prog[skip_at] = bne(31, 30, SKIP_PC - skip_at)

# ---------------------------- emit hex ---------------------------------------
out = {"neg": "irq_neg.hex", "armed": "irq_armed.hex"}.get(MODE, "irq.hex")
build_dir = Path(__file__).parent / "build"
build_dir.mkdir(exist_ok=True)
hex_path = build_dir / out

max_addr = max(prog.keys())
n_words = (max_addr // 4) + 1
lines = []
for wa in range(n_words):
    lines.append(f"{prog.get(wa*4, 0x00000013):08x}")
hex_path.write_text("\n".join(lines) + "\n")
print(f"Wrote {hex_path} — {n_words} words  (MODE={MODE})")
print(f"FAIL_PC=0x{FAIL_PC:08x}  HANDLER=0x{HANDLER:08x}  SKIP_PC=0x{SKIP_PC:08x}")
