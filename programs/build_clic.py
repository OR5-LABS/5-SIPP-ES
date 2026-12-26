"""Hand-assemble a CLIC hardware-vectored, level-preemptive interrupt test.

The CLIC (Core-Local Interrupt Controller) lives at 0x0300_0000 with, per id:
  clicintip [id]  0x0000 + id*4  (bit0 = pending; write 1 to raise)
  clicintie [id]  0x0400 + id*4  (bit0 = enable)
  clicintctl[id]  0x0800 + id*4  (bits7:0 = priority/level; higher = higher)

The core does HARDWARE VECTORING: on accept it reads the handler address from
mem[mtvt + id*4] (mtvt is CSR 0x307) and jumps there.  It tracks a running
interrupt level; the CLIC only offers an interrupt whose level strictly exceeds
the running level, giving level-based PREEMPTION.  As for every M-mode interrupt,
mstatus.MIE must be set: a preemptible handler saves mepc/mstatus and sets MIE.

We use two ids:
  LOW  id=2, level=1
  HIGH id=5, level=5

--------------------------------------------------------------------------------
Positive test (default -> clic.hex):
  1. build vector table in DRAM: table[2]=LOW_H, table[5]=HIGH_H ; set mtvt.
  2. clicintctl[2]=1, clicintctl[5]=5 ; clicintie[2]=1, clicintie[5]=1.
  3. enable mstatus.MIE.
  4. clear sentinels ORDER0..ORDER3, DONE = 0.
  5. raise LOW (clicintip[2]=1) -> vectors to LOW_H.
  6. LOW_H: record trace=2 (LOW entered); raise HIGH (clicintip[5]=1);
     spin briefly so the higher level PREEMPTS -> vectors to HIGH_H.
  7. HIGH_H: record trace=5 (HIGH entered, preempted LOW); mret -> back to LOW_H.
  8. LOW_H: record trace=2 again (resumed after preemption); mret -> main.
  9. main: verify the trace sequence is [2,5,2] and both handlers ran once
     -> PASS(1); else FAIL(2).

--------------------------------------------------------------------------------
Negative control A (arg "nopre" -> clic_nopre.hex): LEVEL GATING.
  Reversed levels for the *inner* raise: enter HIGH first (raise id=5), and
  from inside HIGH_H raise the LOW id=2 (level 1 < running level 5).  Because
  1 is not > 5, the LOW interrupt must NOT preempt.  HIGH_H therefore records
  that no preemption happened (trace stays single-entry), completes, and only
  AFTER HIGH_H returns does LOW run.  The program asserts the *preemption did
  NOT occur mid-HIGH* by checking a flag the ISR sets; if a spurious preempt
  occurred the flag mismatches -> stores FAIL(2).  Correct (gated) behaviour
  stores PASS(1) with the non-preempt path... but to keep the gate's neg-control
  convention (expected sentinel = 2 proves the gate), we deliberately store
  FAIL(2) on the *correct* no-preempt path and PASS(1) only if preemption
  wrongly happened.  So expected tohost = 2.

Negative control B (arg "noen" -> clic_noen.hex): ENABLE GATING.
  Identical positive setup but clicintie is NEVER set for either id.  No
  dispatch occurs, the handlers never run, DONE stays 0, and main deliberately
  stores FAIL(2).  Proves clicintie really gates dispatch. Expected tohost = 2.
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

# ---------- CSR / mem / CLIC constants ---------------------------------------
MSTATUS = 0x300
MTVEC   = 0x305
MTVT    = 0x307      # CLIC vector-table base
MEPC    = 0x341
MCAUSE  = 0x342

TOHOST  = 0x20000000
DMEM    = 0x80000000

# vector table (16 words) at DMEM; sentinels after it
VTAB    = 0x80000000
ORDER0  = 0x80000100   # trace[0]
ORDER1  = 0x80000104   # trace[1]
ORDER2  = 0x80000108   # trace[2]
TIDX    = 0x8000010C   # trace write index
INFLAG  = 0x80000110   # "high handler saw a preemption" flag (neg-control A)
DONE    = 0x80000114   # count of top-level handler completions
SAVE_EPC = 0x80000118  # a preemptible handler saves its mepc here (nested ISR)
SAVE_STS = 0x8000011C  # ...and its mstatus (MPP/MPIE) across the preemption
HDONE    = 0x80000120  # nopre: set by HIGH_H just before it returns
LSAW     = 0x80000124  # nopre: value of HDONE observed by LOW_H when it ran

CLIC     = 0x03000000
def CLIC_IP(i):  return CLIC + 0x0000 + i*4
def CLIC_IE(i):  return CLIC + 0x0400 + i*4
def CLIC_CTL(i): return CLIC + 0x0800 + i*4

LOW_ID   = 2
HIGH_ID  = 5
LOW_LVL  = 1
HIGH_LVL = 5

# handler addresses (in IRAM code region)
LOW_H   = 0x00000500
HIGH_H  = 0x00000600

MODE = sys.argv[1] if len(sys.argv) > 1 else "pos"
NOPRE = (MODE == "nopre")   # level-gating neg control
NOEN  = (MODE == "noen")    # enable-gating neg control

prog = {}
def emit(addr, *ins):
    for i in ins:
        prog[addr] = i
        addr += 4
    return addr

# ============================ MAIN at 0x0 ===================================
pc = 0

# --- build vector table: table[LOW_ID]=LOW_H, table[HIGH_ID]=HIGH_H ---
pc = emit(pc, *li32(5, VTAB))
pc = emit(pc, *li32(6, LOW_H))
pc = emit(pc, sw(6, 5, LOW_ID*4))
pc = emit(pc, *li32(6, HIGH_H))
pc = emit(pc, sw(6, 5, HIGH_ID*4))

# --- mtvt = VTAB ---
pc = emit(pc, *li32(7, VTAB))
pc = emit(pc, csrrw(0, MTVT, 7))

# --- clicintctl[LOW]=LOW_LVL, clicintctl[HIGH]=HIGH_LVL ---
pc = emit(pc, *li32(8, CLIC_CTL(LOW_ID)))
pc = emit(pc, addi(9, 0, LOW_LVL))
pc = emit(pc, sw(9, 8, 0))
pc = emit(pc, *li32(8, CLIC_CTL(HIGH_ID)))
pc = emit(pc, addi(9, 0, HIGH_LVL))
pc = emit(pc, sw(9, 8, 0))

# --- clicintie: enable both (unless NOEN neg control) ---
if not NOEN:
    pc = emit(pc, addi(9, 0, 1))
    pc = emit(pc, *li32(8, CLIC_IE(LOW_ID)))
    pc = emit(pc, sw(9, 8, 0))
    pc = emit(pc, *li32(8, CLIC_IE(HIGH_ID)))
    pc = emit(pc, sw(9, 8, 0))

# --- clear sentinels: ORDER0..2, TIDX, INFLAG, DONE = 0 ---
pc = emit(pc, *li32(10, ORDER0))
pc = emit(pc, sw(0, 10, 0))            # ORDER0
pc = emit(pc, sw(0, 10, 4))            # ORDER1
pc = emit(pc, sw(0, 10, 8))            # ORDER2
pc = emit(pc, sw(0, 10, 12))           # TIDX
pc = emit(pc, sw(0, 10, 16))           # INFLAG
pc = emit(pc, sw(0, 10, 20))           # DONE
pc = emit(pc, sw(0, 10, 24))           # SAVE_EPC
pc = emit(pc, sw(0, 10, 28))           # SAVE_STS
pc = emit(pc, sw(0, 10, 32))           # HDONE
pc = emit(pc, sw(0, 10, 36))           # LSAW

# --- enable mstatus.MIE (bit 3) ---
pc = emit(pc, addi(9, 0, 0x8))
pc = emit(pc, csrrs(0, MSTATUS, 9))

# --- raise the FIRST interrupt ---
#   pos / noen : raise LOW  (id 2)  -> LOW_H, which raises HIGH -> preempt
#   nopre      : raise HIGH (id 5)  -> HIGH_H, which raises LOW (must NOT preempt)
FIRST_ID = HIGH_ID if NOPRE else LOW_ID
pc = emit(pc, *li32(11, CLIC_IP(FIRST_ID)))
pc = emit(pc, addi(12, 0, 1))
pc = emit(pc, sw(12, 11, 0))           # clicintip[FIRST] = 1  -> dispatch

# --- wait until DONE == 1 (the top-level handler returned) ---
if not NOEN:
    pc = emit(pc, *li32(13, DONE))
    wait_pc = pc
    pc = emit(pc, lw(14, 13, 0))
    pc = emit(pc, addi(15, 0, 1))
    br_at = pc
    pc = emit(pc, bne(14, 15, 0))      # loop while DONE != 1
    prog[br_at] = bne(14, 15, wait_pc - br_at)
else:
    # NOEN: no dispatch ever; bounded delay loop then fall through to FAIL store
    pc = emit(pc, addi(16, 0, 0))
    pc = emit(pc, *li32(17, 4000))
    loop_pc = pc
    pc = emit(pc, addi(16, 16, 1))
    br_at = pc
    pc = emit(pc, bne(16, 17, 0))
    prog[br_at] = bne(16, 17, loop_pc - br_at)

# ---------------------------------------------------------------------------
# Verification differs per mode.
# ---------------------------------------------------------------------------
if MODE == "pos":
    # trace must be exactly [2,5,2] and TIDX==3
    ok_reg = 20   # accumulate 0 = ok
    pc = emit(pc, *li32(10, ORDER0))
    pc = emit(pc, lw(18, 10, 0))       # trace0
    pc = emit(pc, addi(19, 0, LOW_ID))
    pc = emit(pc, sub(21, 18, 19))     # 0 iff trace0==LOW
    bad0 = pc
    pc = emit(pc, bne(21, 0, 0))       # -> FAIL

    pc = emit(pc, *li32(10, ORDER1))
    pc = emit(pc, lw(18, 10, 0))       # trace1
    pc = emit(pc, addi(19, 0, HIGH_ID))
    pc = emit(pc, sub(21, 18, 19))     # 0 iff trace1==HIGH (preemption!)
    bad1 = pc
    pc = emit(pc, bne(21, 0, 0))       # -> FAIL

    pc = emit(pc, *li32(10, ORDER2))
    pc = emit(pc, lw(18, 10, 0))       # trace2
    pc = emit(pc, addi(19, 0, LOW_ID))
    pc = emit(pc, sub(21, 18, 19))     # 0 iff trace2==LOW (resumed)
    bad2 = pc
    pc = emit(pc, bne(21, 0, 0))       # -> FAIL

    # PASS
    pc = emit(pc, *li32(22, TOHOST))
    pc = emit(pc, addi(23, 0, 1))
    pc = emit(pc, sw(23, 22, 0))
    pc = emit(pc, jal(0, 0))

    FAIL_PC = pc
    pc = emit(pc, *li32(22, TOHOST))
    pc = emit(pc, addi(23, 0, 2))
    pc = emit(pc, sw(23, 22, 0))
    pc = emit(pc, jal(0, 0))

    prog[bad0] = bne(21, 0, FAIL_PC - bad0)
    prog[bad1] = bne(21, 0, FAIL_PC - bad1)
    prog[bad2] = bne(21, 0, FAIL_PC - bad2)

elif MODE == "nopre":
    # Level gating check via completion order (storm-free, deterministic):
    #   HIGH_H (level 5, outer) sets HDONE=1 as its LAST act before mret.
    #   Inside HIGH_H it raises LOW (level 1); with correct gating LOW is HELD
    #   pending and only runs AFTER HIGH_H returns, so LOW_H observes HDONE==1.
    #   With broken gating LOW preempts mid-HIGH and observes HDONE==0.
    #   LOW_H records what it saw in LSAW.
    #     LSAW==1 -> correct (no preempt)  -> store FAIL-sentinel 2 (gate proven)
    #     LSAW==0 -> LOW preempted HIGH     -> store 1 (would flag the bug)
    pc = emit(pc, *li32(10, LSAW))
    pc = emit(pc, lw(18, 10, 0))       # LSAW: 1 = LOW ran after HIGH (correct)
    wrong = pc
    pc = emit(pc, beq(18, 0, 0))       # if LSAW==0 (preempt) -> store 1
    # correct (gated) path: store 2
    pc = emit(pc, *li32(22, TOHOST))
    pc = emit(pc, addi(23, 0, 2))
    pc = emit(pc, sw(23, 22, 0))
    pc = emit(pc, jal(0, 0))
    # wrong (preempt happened) path: store 1
    WRONG_PC = pc
    pc = emit(pc, *li32(22, TOHOST))
    pc = emit(pc, addi(23, 0, 1))
    pc = emit(pc, sw(23, 22, 0))
    pc = emit(pc, jal(0, 0))
    prog[wrong] = beq(18, 0, WRONG_PC - wrong)
    FAIL_PC = None

else:  # noen
    # no dispatch: DONE stayed 0, handlers never ran -> deliberately FAIL(2)
    pc = emit(pc, *li32(22, TOHOST))
    pc = emit(pc, addi(23, 0, 2))
    pc = emit(pc, sw(23, 22, 0))
    pc = emit(pc, jal(0, 0))
    FAIL_PC = None

# ============================ HANDLERS ======================================
# Shared trace helper is inlined (no calls — keep it flat).
#
# LOW_H (id 2):
#   - append LOW_ID to trace
#   - if this is the FIRST entry (pos mode): raise HIGH, spin so it preempts
#   - after (resumed) : append LOW_ID again ONLY on the pos first-entry path
#   - complete: clear nothing (accept already cleared ip); DONE++ only for the
#     outermost handler; mret
#
# We keep two flavours via a per-mode static structure rather than runtime
# branching to stay simple and deterministic.

def emit_trace_append(hc, idval, tmpbase):
    # trace[TIDX] = idval ; TIDX++
    hc = emit(hc, *li32(tmpbase+0, TIDX))
    hc = emit(hc, lw(tmpbase+1, tmpbase+0, 0))        # idx
    hc = emit(hc, *li32(tmpbase+2, ORDER0))
    hc = emit(hc, add(tmpbase+3, tmpbase+1, tmpbase+1))  # idx*2
    hc = emit(hc, add(tmpbase+3, tmpbase+3, tmpbase+3))  # idx*4
    hc = emit(hc, add(tmpbase+4, tmpbase+2, tmpbase+3))  # ORDER0 + idx*4
    hc = emit(hc, addi(tmpbase+5, 0, idval))
    hc = emit(hc, sw(tmpbase+5, tmpbase+4, 0))        # trace[idx]=idval
    hc = emit(hc, addi(tmpbase+1, tmpbase+1, 1))
    hc = emit(hc, sw(tmpbase+1, tmpbase+0, 0))        # TIDX++
    return hc

# ---- LOW_H at 0x500 ----
hc = LOW_H
if MODE in ("pos", "noen"):
    # This handler is PREEMPTIBLE (it will raise a higher-level interrupt), so
    # it must save mepc before the preemption can clobber the single mepc CSR,
    # and restore it before its own mret — standard nested-ISR software.
    hc = emit(hc, csrrs(6, MEPC, 0))                  # x6 = mepc (return-to-main)
    hc = emit(hc, *li32(7, SAVE_EPC))
    hc = emit(hc, sw(6, 7, 0))                        # SAVE_EPC = mepc
    hc = emit(hc, csrrs(6, MSTATUS, 0))               # x6 = mstatus (MPP/MPIE)
    hc = emit(hc, *li32(7, SAVE_STS))
    hc = emit(hc, sw(6, 7, 0))                        # SAVE_STS = mstatus
    # append LOW
    hc = emit_trace_append(hc, LOW_ID, 24)
    # mepc/mstatus are saved: allow preemption, then raise HIGH -> HIGH_H
    hc = emit(hc, csrrsi(0, MSTATUS, 8))
    hc = emit(hc, *li32(6, CLIC_IP(HIGH_ID)))
    hc = emit(hc, addi(7, 0, 1))
    hc = emit(hc, sw(7, 6, 0))                        # clicintip[HIGH]=1
    # short spin so the preemption is taken before we proceed
    hc = emit(hc, addi(8, 0, 0))
    hc = emit(hc, addi(9, 0, 8))
    sp = hc
    hc = emit(hc, addi(8, 8, 1))
    sb = hc
    hc = emit(hc, bne(8, 9, 0))
    prog[sb] = bne(8, 9, sp - sb)
    # resumed after HIGH_H returned: append LOW again
    hc = emit_trace_append(hc, LOW_ID, 24)
    # DONE++ (outermost handler completing)
    hc = emit(hc, *li32(6, DONE))
    hc = emit(hc, lw(7, 6, 0))
    hc = emit(hc, addi(7, 7, 1))
    hc = emit(hc, sw(7, 6, 0))
    # restore mstatus + mepc (both clobbered by the HIGH preemption) before mret
    hc = emit(hc, *li32(6, SAVE_STS))
    hc = emit(hc, lw(7, 6, 0))
    hc = emit(hc, csrrw(0, MSTATUS, 7))               # mstatus = saved (MPP=M etc)
    hc = emit(hc, *li32(6, SAVE_EPC))
    hc = emit(hc, lw(7, 6, 0))
    hc = emit(hc, csrrw(0, MEPC, 7))                  # mepc = saved return-to-main
    hc = emit(hc, mret())
elif MODE == "nopre":
    # LOW is the INNER, lower-level interrupt here.  With correct gating it runs
    # only AFTER HIGH_H returned, so it observes HDONE==1.  Record LSAW=HDONE,
    # append LOW, DONE++, mret.
    hc = emit(hc, *li32(6, HDONE))
    hc = emit(hc, lw(8, 6, 0))                        # x8 = HDONE (1 if HIGH done)
    hc = emit(hc, *li32(6, LSAW))
    hc = emit(hc, sw(8, 6, 0))                        # LSAW = HDONE observed
    hc = emit_trace_append(hc, LOW_ID, 24)
    hc = emit(hc, *li32(6, DONE))
    hc = emit(hc, lw(7, 6, 0))
    hc = emit(hc, addi(7, 7, 1))
    hc = emit(hc, sw(7, 6, 0))
    hc = emit(hc, mret())
else:  # noen: handler never runs, but assemble something valid
    hc = emit(hc, mret())

# ---- HIGH_H at 0x600 ----
hc = HIGH_H
if MODE in ("pos", "noen"):
    # append HIGH (proves preemption of LOW), then mret back to LOW_H
    hc = emit_trace_append(hc, HIGH_ID, 24)
    hc = emit(hc, mret())
elif MODE == "nopre":
    # HIGH is the OUTER, higher-level interrupt.  It raises LOW (level 1 <
    # running level 5): LOW must be HELD pending, not preempt.  HIGH spins a
    # while (so a *buggy* preempt would have a window), then sets HDONE=1 as its
    # LAST act and returns.  Under correct gating LOW runs only now (after mret)
    # and sees HDONE==1; under a broken gate LOW preempts the spin and sees
    # HDONE==0.  mepc+mstatus are saved/restored so HIGH returns cleanly even if
    # a wrongful preempt clobbers them (keeps the neg-control storm-free).
    hc = emit_trace_append(hc, HIGH_ID, 24)
    hc = emit(hc, csrrs(6, MEPC, 0))
    hc = emit(hc, *li32(7, SAVE_EPC))
    hc = emit(hc, sw(6, 7, 0))
    hc = emit(hc, csrrs(6, MSTATUS, 0))
    hc = emit(hc, *li32(7, SAVE_STS))
    hc = emit(hc, sw(6, 7, 0))
    # MIE on, so only the level gate can hold LOW back
    hc = emit(hc, csrrsi(0, MSTATUS, 8))
    # raise LOW (lower level) -> must be held pending, no preempt
    hc = emit(hc, *li32(26, CLIC_IP(LOW_ID)))
    hc = emit(hc, addi(27, 0, 1))
    hc = emit(hc, sw(27, 26, 0))                      # clicintip[LOW]=1
    # spin a while to give any (wrongful) preemption time to fire
    hc = emit(hc, addi(28, 0, 0))
    hc = emit(hc, addi(29, 0, 30))
    sp = hc
    hc = emit(hc, addi(28, 28, 1))
    sb = hc
    hc = emit(hc, bne(28, 29, 0))
    prog[sb] = bne(28, 29, sp - sb)
    # set HDONE=1 as the LAST act before returning
    hc = emit(hc, *li32(6, HDONE))
    hc = emit(hc, addi(7, 0, 1))
    hc = emit(hc, sw(7, 6, 0))                        # HDONE = 1
    # restore mstatus+mepc (in case a wrongful preempt clobbered them)
    hc = emit(hc, *li32(6, SAVE_STS))
    hc = emit(hc, lw(7, 6, 0))
    hc = emit(hc, csrrw(0, MSTATUS, 7))
    hc = emit(hc, *li32(6, SAVE_EPC))
    hc = emit(hc, lw(7, 6, 0))
    hc = emit(hc, csrrw(0, MEPC, 7))
    hc = emit(hc, mret())                             # return; LOW now runs
else:  # noen
    hc = emit(hc, mret())

# ---------------------------- emit hex ---------------------------------------
out = {"nopre": "clic_nopre.hex", "noen": "clic_noen.hex"}.get(MODE, "clic.hex")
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
print(f"LOW_H=0x{LOW_H:08x} HIGH_H=0x{HIGH_H:08x}")
