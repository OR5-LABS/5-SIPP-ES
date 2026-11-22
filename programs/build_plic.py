"""Hand-assemble an RV32IMAC PLIC external-interrupt test for 5-SIPP-ES.

The SoC exposes a software IRQ-inject register at 0x2000_2000: writing bit k
pulses PLIC source id (k+3) for one cycle, which the PLIC's sticky pending latch
captures.  We use two sources of DIFFERENT priority and prove PLIC arbitration:

Positive test (default -> plic.hex):
  1. mtvec = HANDLER
  2. PLIC config:
       priority[src3] = 1  (LOW)
       priority[src4] = 7  (HIGH)
       M-enable bits for src3 and src4
       M-threshold = 0
  3. enable mstatus.MIE and mie.MEIE (bit 11 = 0x800)
  4. clear sentinel words: ORDER0, ORDER1, DONE = 0
  5. raise BOTH sources at once: write 0b011 to 0x2000_2000 (bits 0,1 -> src3,src4)
  6. spin-wait until DONE == 2 (both ISRs ran)
  7. main checks: ORDER0 == 4 (high-priority src4 claimed FIRST)
                  ORDER1 == 3 (low-priority src3 claimed SECOND)
     -> PASS(1) to tohost, else FAIL(2).

  ISR (M external, mcause 0x8000000B):
     - read PLIC M-claim (0x0C20_0004) -> claimed source id
     - if mcause != 0x8000000B -> skip (leave sentinels -> main FAILs)
     - store the claimed id into ORDER[DONE], DONE++
     - write the id back to claim/complete (0x0C20_0004) to complete it
     - mret  (level source already de-asserted; pending cleared on claim, so
       no re-entry)

Negative control (arg "neg" -> plic_neg.hex):
  Identical, but mie.MEIE is NEVER set (external interrupt gated off).  Instead
  of an interrupt-driven wait, a bounded delay loop runs.  Because MEIE is
  gonzo-gated, the ISR never runs, DONE stays 0, ORDER stays 0, and main
  deliberately stores FAIL(2).  Proves the interrupt is gated by mie.MEIE.

Layout: main at 0x0, handler at 0x400.  DRAM at 0x80000000, PLIC at 0x0C000000.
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
SWIRQ    = 0x20002000           # SW IRQ-inject: bit0->src3, bit1->src4, bit2->src5
DMEM     = 0x80000000
ORDER0   = 0x80000020           # first-claimed source id
ORDER1   = 0x80000024           # second-claimed source id
DONE     = 0x80000028           # count of ISRs completed

# PLIC register map (base 0x0C00_0000)
PLIC          = 0x0C000000
PLIC_PRIO3    = PLIC + 0x0000000C  # priority[id=3]   (0x04 + 4*(id-1))
PLIC_PRIO4    = PLIC + 0x00000010  # priority[id=4]
PLIC_ENABLE_M = PLIC + 0x00002000  # M-context enable bitmask (bit id)
PLIC_THRESH_M = PLIC + 0x00200000  # M-threshold
PLIC_CLAIM_M  = PLIC + 0x00200004  # M-claim/complete

HANDLER  = 0x400
CAUSE_MEXT = 0x8000000B

MODE = sys.argv[1] if len(sys.argv) > 1 else "pos"
NEG  = (MODE == "neg")          # MEIE OFF -> gated -> expect FAIL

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

# ---- PLIC config ----
# priority[3] = 1 (low)
pc = emit(pc, *li32(6, PLIC_PRIO3))
pc = emit(pc, addi(7, 0, 1))
pc = emit(pc, sw(7, 6, 0))
# priority[4] = 7 (high)
pc = emit(pc, *li32(6, PLIC_PRIO4))
pc = emit(pc, addi(7, 0, 7))
pc = emit(pc, sw(7, 6, 0))
# M-enable bits for src3 (bit3=0x8) and src4 (bit4=0x10) -> 0x18
pc = emit(pc, *li32(6, PLIC_ENABLE_M))
pc = emit(pc, addi(7, 0, 0x18))
pc = emit(pc, sw(7, 6, 0))
# M-threshold = 0
pc = emit(pc, *li32(6, PLIC_THRESH_M))
pc = emit(pc, sw(0, 6, 0))

# ---- clear sentinels ORDER0/ORDER1/DONE = 0 ----
pc = emit(pc, *li32(6, ORDER0))
pc = emit(pc, sw(0, 6, 0))
pc = emit(pc, sw(0, 6, 4))       # ORDER1
pc = emit(pc, sw(0, 6, 8))       # DONE

# ---- enable mstatus.MIE (use register form: csrrsi immediate path reads the
#      rs1-field register in this core, so use csrrs with a real register) ----
pc = emit(pc, addi(9, 0, 0x8))
pc = emit(pc, csrrs(0, MSTATUS, 9))

# ---- enable mie.MEIE (bit 11 = 0x800) UNLESS gated negative control ----
if not NEG:
    pc = emit(pc, *li32(10, 0x800))
    pc = emit(pc, csrrs(0, MIE, 10))

# ---- raise BOTH sources: write 0b011 to SWIRQ (bit0->src3, bit1->src4) ----
pc = emit(pc, *li32(11, SWIRQ))
pc = emit(pc, addi(12, 0, 0b011))
pc = emit(pc, sw(12, 11, 0))

if not NEG:
    # wait until DONE == 2 (both ISRs ran)
    pc = emit(pc, *li32(13, DONE))
    wait_pc = pc
    pc = emit(pc, lw(14, 13, 0))     # x14 = DONE
    pc = emit(pc, addi(15, 0, 2))
    br_at = pc
    pc = emit(pc, bne(14, 15, 0))    # patched: loop while DONE != 2
    prog[br_at] = bne(14, 15, wait_pc - br_at)
else:
    # bounded delay loop (interrupt gated -> ISR never runs)
    pc = emit(pc, addi(16, 0, 0))
    pc = emit(pc, *li32(17, 4000))
    loop_pc = pc
    pc = emit(pc, addi(16, 16, 1))
    br_at = pc
    pc = emit(pc, bne(16, 17, 0))
    prog[br_at] = bne(16, 17, loop_pc - br_at)

# ---- check ORDER0 == 4 (high-prio first) and ORDER1 == 3 (low-prio second) --
# NOTE: the synchronous BRAM asserts read-valid one cycle after an address
# change, so two back-to-back loads to *different* addresses can alias.  We
# separate each load with independent address setup + a check so every load
# gets its own valid cycle.
pc = emit(pc, *li32(6, ORDER0))
pc = emit(pc, lw(18, 6, 0))          # x18 = ORDER0
# x18 must == 4
pc = emit(pc, addi(20, 0, 4))
bne_fail = pc
pc = emit(pc, bne(18, 20, 0))        # patched to FAIL
# reload base and load ORDER1 (fresh address stream -> own valid cycle)
pc = emit(pc, *li32(6, ORDER1))
pc = emit(pc, lw(19, 6, 0))          # x19 = ORDER1
# x19 must == 3
pc = emit(pc, addi(21, 0, 3))
bne_fail2 = pc
pc = emit(pc, bne(19, 21, 0))        # patched to FAIL

# PASS: tohost = 1
pc = emit(pc, *li32(22, TOHOST))
pc = emit(pc, addi(23, 0, 1))
pc = emit(pc, sw(23, 22, 0))
pc = emit(pc, jal(0, 0))

# FAIL: tohost = 2
FAIL_PC = pc
pc = emit(pc, *li32(22, TOHOST))
pc = emit(pc, addi(23, 0, 2))
pc = emit(pc, sw(23, 22, 0))
pc = emit(pc, jal(0, 0))

prog[bne_fail]  = bne(18, 20, FAIL_PC - bne_fail)
prog[bne_fail2] = bne(19, 21, FAIL_PC - bne_fail2)

# ============================ HANDLER at 0x400 ==============================
# M external ISR: claim, record order, complete, mret.
hc = HANDLER
# verify mcause == 0x8000000B
hc = emit(hc, csrrs(31, MCAUSE, 0))          # x31 = mcause
hc = emit(hc, *li32(30, CAUSE_MEXT))
skip_at = hc
hc = emit(hc, bne(31, 30, 0))                # patched to SKIP (leave sentinels)

# read PLIC claim -> x28 = source id
hc = emit(hc, *li32(27, PLIC_CLAIM_M))
hc = emit(hc, lw(28, 27, 0))                 # x28 = claimed id

# ORDER[DONE] = x28 ; store at ORDER0 + 4*DONE
hc = emit(hc, *li32(26, DONE))
hc = emit(hc, lw(25, 26, 0))                 # x25 = DONE
hc = emit(hc, *li32(24, ORDER0))
# addr = ORDER0 + (DONE<<2)  -> compute DONE*4
hc = emit(hc, add(23, 25, 25))               # x23 = DONE*2
hc = emit(hc, add(23, 23, 23))               # x23 = DONE*4
hc = emit(hc, add(22, 24, 23))               # x22 = ORDER0 + DONE*4
hc = emit(hc, sw(28, 22, 0))                 # ORDER[DONE] = claimed id

# DONE++
hc = emit(hc, addi(25, 25, 1))
hc = emit(hc, sw(25, 26, 0))                 # DONE = DONE+1

# complete: write claimed id back to claim/complete
hc = emit(hc, sw(28, 27, 0))                 # PLIC_CLAIM_M = id

SKIP_PC = hc
# mret (external interrupt -> mepc already points at the interrupted instr;
# no +4 needed, we resume the spin-wait loop)
hc = emit(hc, mret())

prog[skip_at] = bne(31, 30, SKIP_PC - skip_at)

# ---------------------------- emit hex ---------------------------------------
out = {"neg": "plic_neg.hex"}.get(MODE, "plic.hex")
build_dir = Path(__file__).parent / "build"
build_dir.mkdir(exist_ok=True)
hex_path = build_dir / out

max_addr = max(prog.keys())
n_words = (max_addr // 4) + 1
lines = []
for wa in range(n_words):
    lines.append(f"{prog.get(wa*4, 0x00000013):08x}")
hex_path.write_text("\n".join(lines) + "\n")
print(f"Wrote {hex_path} - {n_words} words  (MODE={MODE})")
print(f"FAIL_PC=0x{FAIL_PC:08x}  HANDLER=0x{HANDLER:08x}  SKIP_PC=0x{SKIP_PC:08x}")
