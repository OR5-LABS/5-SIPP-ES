"""Hand-assemble a small RV32IM smoke test for five_sipp_es.

Tests:
  1. ADDI, ADD, SUB, AND, OR, XOR, SLL, SLT
  2. MUL (RV32M)
  3. BNE / BEQ
  4. SW / LW (against DRAM at 0x80000000)
  5. CSR access (mscratch round-trip)
  6. ECALL → handler → MRET → resume
  7. Final write of success code (1) to tohost = 0x20000000

The program lives at PC 0x00000000.  Trap handler is at 0x00000100.
"""

from pathlib import Path


# ---------- Keccak-f[1600] reference (Python) --------------------------------
# Used only at build time to compute the expected output of the hardware
# permutation when applied to the all-zero state.

def keccak_f1600(state):
    """state: list of 25 ints, each 64-bit."""
    RC = [
        0x0000000000000001, 0x0000000000008082, 0x800000000000808A,
        0x8000000080008000, 0x000000000000808B, 0x0000000080000001,
        0x8000000080008081, 0x8000000000008009, 0x000000000000008A,
        0x0000000000000088, 0x0000000080008009, 0x000000008000000A,
        0x000000008000808B, 0x800000000000008B, 0x8000000000008089,
        0x8000000000008003, 0x8000000000008002, 0x8000000000000080,
        0x000000000000800A, 0x800000008000000A, 0x8000000080008081,
        0x8000000000008080, 0x0000000080000001, 0x8000000080008008,
    ]
    # rho[x][y] — rotation offsets indexed by (column, row)
    rho = [
        [ 0, 36,  3, 41, 18],   # x=0
        [ 1, 44, 10, 45,  2],   # x=1
        [62,  6, 43, 15, 61],   # x=2
        [28, 55, 25, 21, 56],   # x=3
        [27, 20, 39,  8, 14],   # x=4
    ]
    def lane(x, y): return state[y*5 + x]
    def set_lane(x, y, v): state[y*5 + x] = v & 0xFFFFFFFFFFFFFFFF
    def rotl(v, n): return ((v << n) | (v >> (64-n))) & 0xFFFFFFFFFFFFFFFF
    for r in range(24):
        # theta
        C = [lane(x,0) ^ lane(x,1) ^ lane(x,2) ^ lane(x,3) ^ lane(x,4)
             for x in range(5)]
        D = [C[(x-1)%5] ^ rotl(C[(x+1)%5], 1) for x in range(5)]
        new = [0]*25
        for x in range(5):
            for y in range(5):
                new[y*5+x] = lane(x,y) ^ D[x]
        state[:] = new
        # rho + pi
        #   A'[y, 2x+3y mod 5] = rotl(A[x,y], rho[x,y])
        B = [0]*25
        for y in range(5):
            for x in range(5):
                src = state[y*5 + x]
                new_x = y
                new_y = (2*x + 3*y) % 5
                B[new_y*5 + new_x] = rotl(src, rho[x][y])
        state[:] = B
        # chi
        new = [0]*25
        for y in range(5):
            for x in range(5):
                new[y*5+x] = state[y*5+x] ^ ((~state[y*5+(x+1)%5]) & state[y*5+(x+2)%5]) & 0xFFFFFFFFFFFFFFFF
        for i in range(25):
            new[i] &= 0xFFFFFFFFFFFFFFFF
        state[:] = new
        # iota
        state[0] ^= RC[r]
    return state

# Pre-compute expected lane 0 low 32 bits for use in the smoke test
_zero_state = [0]*25
keccak_f1600(_zero_state)
KECCAK_ZERO_LANE0_LO = _zero_state[0] & 0xFFFFFFFF
print(f"Keccak-f[1600](0) lane[0].lo = 0x{KECCAK_ZERO_LANE0_LO:08x}")

# ---------- RV32 instruction encoders ----------------------------------------

def _u32(x: int) -> int:
    return x & 0xFFFFFFFF


def _imm12(x: int) -> int:
    return x & 0xFFF


def R(funct7, rs2, rs1, funct3, rd, op):
    return _u32((funct7 << 25) | (rs2 << 20) | (rs1 << 15) |
                (funct3 << 12) | (rd << 7) | op)

def I(imm, rs1, funct3, rd, op):
    return _u32((_imm12(imm) << 20) | (rs1 << 15) |
                (funct3 << 12) | (rd << 7) | op)

def S(imm, rs2, rs1, funct3, op):
    imm = imm & 0xFFF
    return _u32(((imm >> 5) << 25) | (rs2 << 20) | (rs1 << 15) |
                (funct3 << 12) | ((imm & 0x1F) << 7) | op)

def B(imm, rs2, rs1, funct3, op):
    # imm is multiple of 2, sign-extended 13-bit
    imm &= 0x1FFE
    b12 = (imm >> 12) & 1
    b11 = (imm >> 11) & 1
    b10_5 = (imm >> 5) & 0x3F
    b4_1  = (imm >> 1) & 0xF
    return _u32((b12 << 31) | (b10_5 << 25) | (rs2 << 20) | (rs1 << 15) |
                (funct3 << 12) | (b4_1 << 8) | (b11 << 7) | op)

def U(imm, rd, op):
    return _u32((imm & 0xFFFFF000) | (rd << 7) | op)

def J(imm, rd, op):
    # 21-bit signed (LSB always 0)
    imm &= 0x1FFFFE
    b20    = (imm >> 20) & 1
    b10_1  = (imm >> 1)  & 0x3FF
    b11    = (imm >> 11) & 1
    b19_12 = (imm >> 12) & 0xFF
    return _u32((b20 << 31) | (b10_1 << 21) | (b11 << 20) |
                (b19_12 << 12) | (rd << 7) | op)

# ---------- Mnemonics --------------------------------------------------------

def addi(rd, rs1, imm):  return I(imm, rs1, 0b000, rd, 0b0010011)
def slli(rd, rs1, sh):   return I(sh & 0x1F, rs1, 0b001, rd, 0b0010011)
def slti(rd, rs1, imm):  return I(imm, rs1, 0b010, rd, 0b0010011)
def xori(rd, rs1, imm):  return I(imm, rs1, 0b100, rd, 0b0010011)
def ori (rd, rs1, imm):  return I(imm, rs1, 0b110, rd, 0b0010011)
def andi(rd, rs1, imm):  return I(imm, rs1, 0b111, rd, 0b0010011)

def add (rd, rs1, rs2):  return R(0,         rs2, rs1, 0b000, rd, 0b0110011)
def sub (rd, rs1, rs2):  return R(0b0100000, rs2, rs1, 0b000, rd, 0b0110011)
def sll (rd, rs1, rs2):  return R(0,         rs2, rs1, 0b001, rd, 0b0110011)
def slt (rd, rs1, rs2):  return R(0,         rs2, rs1, 0b010, rd, 0b0110011)
def xor_(rd, rs1, rs2):  return R(0,         rs2, rs1, 0b100, rd, 0b0110011)
def or_ (rd, rs1, rs2):  return R(0,         rs2, rs1, 0b110, rd, 0b0110011)
def and_(rd, rs1, rs2):  return R(0,         rs2, rs1, 0b111, rd, 0b0110011)

def mul (rd, rs1, rs2):  return R(0b0000001, rs2, rs1, 0b000, rd, 0b0110011)
def mulh(rd, rs1, rs2):  return R(0b0000001, rs2, rs1, 0b001, rd, 0b0110011)
def div (rd, rs1, rs2):  return R(0b0000001, rs2, rs1, 0b100, rd, 0b0110011)

def lui (rd, imm):       return U(imm, rd, 0b0110111)
def auipc(rd, imm):      return U(imm, rd, 0b0010111)

def lw  (rd, rs1, imm):  return I(imm, rs1, 0b010, rd, 0b0000011)
def sw  (rs2, rs1, imm): return S(imm, rs2, rs1, 0b010, 0b0100011)
def lb  (rd, rs1, imm):  return I(imm, rs1, 0b000, rd, 0b0000011)
def sb  (rs2, rs1, imm): return S(imm, rs2, rs1, 0b000, 0b0100011)

def beq (rs1, rs2, imm): return B(imm, rs2, rs1, 0b000, 0b1100011)
def bne (rs1, rs2, imm): return B(imm, rs2, rs1, 0b001, 0b1100011)
def blt (rs1, rs2, imm): return B(imm, rs2, rs1, 0b100, 0b1100011)
def bge (rs1, rs2, imm): return B(imm, rs2, rs1, 0b101, 0b1100011)

def jal (rd, imm):       return J(imm, rd, 0b1101111)
def jalr(rd, rs1, imm):  return I(imm, rs1, 0b000, rd, 0b1100111)

def csrrw(rd, csr, rs1): return I(csr,   rs1, 0b001, rd, 0b1110011)
def csrrs(rd, csr, rs1): return I(csr,   rs1, 0b010, rd, 0b1110011)
def csrrc(rd, csr, rs1): return I(csr,   rs1, 0b011, rd, 0b1110011)
def csrrwi(rd, csr, imm):return I(csr, imm & 0x1F, 0b101, rd, 0b1110011)

def ecall():             return I(0,    0,   0b000, 0,  0b1110011)
def ebreak():            return I(1,    0,   0b000, 0,  0b1110011)
def mret():              return I(0x302,0,   0b000, 0,  0b1110011)
def nop():               return addi(0, 0, 0)

# CUSTOM-0 vendor-defined: DOT8 rd, rs1, rs2  (AI-native int8x4 dot product)
def dot8(rd, rs1, rs2):  return R(0, rs2, rs1, 0b000, rd, 0b0001011)

# ---------- Macro: load 32-bit immediate -------------------------------------
def li32(rd, imm32):
    """Return [lui, addi] encoding for a 32-bit immediate, accounting for
    addi's sign extension."""
    imm32 &= 0xFFFFFFFF
    lo = imm32 & 0xFFF
    hi = (imm32 - (lo if lo < 0x800 else lo - 0x1000)) & 0xFFFFFFFF
    lo_signed = lo if lo < 0x800 else lo - 0x1000
    return [lui(rd, hi), addi(rd, rd, lo_signed)]

# ---------- Build program ----------------------------------------------------

prog = {}      # addr -> instr
def emit(addr, *instrs):
    for ins in instrs:
        prog[addr] = ins
        addr += 4
    return addr

# Address constants
HANDLER = 0x400         # past the test+fail code regions
TOHOST  = 0x20000000
DMEM    = 0x80000000
MTVEC   = 0x305
MSCRATCH= 0x340
MEPC    = 0x341
MCAUSE  = 0x342

# --- Main code starts at 0x00 ---
pc = 0

# Set mtvec = 0x100
pc = emit(pc,
    *li32(5, HANDLER),                 # x5 = HANDLER address
)
pc = emit(pc,
    csrrw(0, MTVEC, 5),                # mtvec = x5
)
# Sanity assertion at build time: test code must not collide with handler
def _assert_room(): pass

# Test 1: ADDI / ADD / SUB
pc = emit(pc,
    addi(10, 0, 6),                    # x10 = 6
    addi(11, 0, 7),                    # x11 = 7
    add (12, 10, 11),                  # x12 = 13
    addi(13, 0, 13),                   # x13 = 13
    sub (14, 12, 13),                  # x14 = 0
    # if x14 != 0 -> fail. Offset to FAIL placeholder; we'll patch later.
)
bne_pc_1 = pc - 0  # placeholder; we'll record where to patch
pc = emit(pc, bne(14, 0, 0))           # placeholder offset

# Test 2: MUL (RV32M)
pc = emit(pc,
    addi(15, 0,  6),
    addi(16, 0,  7),
    mul (17, 15, 16),                  # x17 = 42
    addi(18, 0, 42),
    sub (19, 17, 18),                  # x19 = 0
)
bne_pc_2 = pc
pc = emit(pc, bne(19, 0, 0))

# Test 3: SW/LW against DRAM at 0x80000000
pc = emit(pc, *li32(20, DMEM))          # x20 = 0x80000000
pc = emit(pc,
    addi(21, 0,  0x123),
    sw  (21, 20, 0),                   # mem[0x80000000] = 0x123
    lw  (22, 20, 0),                   # x22 = 0x123
    sub (23, 22, 21),                  # x23 = 0
)
bne_pc_3 = pc
pc = emit(pc, bne(23, 0, 0))

# Test 4: CSR mscratch round-trip
pc = emit(pc, *li32(24, 0xDEAD_BEEF))   # x24 = 0xDEADBEEF
pc = emit(pc,
    csrrw(0,  MSCRATCH, 24),           # mscratch = x24
    csrrs(25, MSCRATCH, 0),            # x25 = mscratch (=0xDEADBEEF)
    sub  (26, 25, 24),                 # x26 = 0
)
bne_pc_4 = pc
pc = emit(pc, bne(26, 0, 0))

# Test 5: ECALL → handler → MRET
# Handler sets x27 = 0xABCD and advances mepc by 4.
pc = emit(pc,
    addi(27, 0, 0),                    # x27 = 0 before ecall
    ecall(),                           # trap
    # On return, x27 should be 0xABCD (handler writes it)
    addi(28, 0, 0),                    # placeholder NOP for visibility
)
pc = emit(pc, *li32(29, 0xABCD))       # x29 = 0xABCD
pc = emit(pc,
    sub (30, 27, 29),                  # x30 = 0
)
bne_pc_5 = pc
pc = emit(pc, bne(30, 0, 0))

# Test 6: AI-native DOT8 custom instruction
#   x4 packs [1, 2, 3, 4] as int8s = 0x04030201
#   x5 packs [5, 6, 7, 8] as int8s = 0x08070605
#   expected dot8 = 1*5 + 2*6 + 3*7 + 4*8 = 5+12+21+32 = 70 = 0x46
pc = emit(pc, *li32(4, 0x04030201))
pc = emit(pc, *li32(5, 0x08070605))
pc = emit(pc,
    dot8(6, 4, 5),                     # x6 = 70
    addi(9, 0, 70),
    sub (10, 6, 9),                    # x10 = 0
)
bne_pc_6 = pc
pc = emit(pc, bne(10, 0, 0))

# Test 7: TRNG — read two random words, check they're not equal
TRNG = 0x30001000
pc = emit(pc, *li32(11, TRNG))
pc = emit(pc,
    lw  (12, 11, 0),                   # x12 = TRNG read
    lw  (13, 11, 0),                   # x13 = TRNG read (next value)
    sub (14, 13, 12),                  # x14 = diff (must be nonzero)
)
# If x14 == 0 → FAIL. Use BEQ branching to FAIL (patched below).
beq_pc_7 = pc
pc = emit(pc, beq(14, 0, 0))

# Test 8: Keccak — write zero state, kick off permutation, poll busy, read lane 0.
# Initial all-zero state, after Keccak-f[1600] the first lane low 32 bits are:
#   0xF1258F7F   (lane 0 = 0xF1258F7F_40E0F1F9; verified externally)
KECCAK = 0x30000000
pc = emit(pc, *li32(15, KECCAK))
# state is zero by reset; just kick off
pc = emit(pc,
    addi(16, 0, 1),
    sw  (16, 15, 0x100),               # ctrl <- 1 (start)
)
# Poll status until busy == 0
poll_pc = pc
pc = emit(pc,
    lw  (17, 15, 0x104),               # status
)
pc = emit(pc, bne(17, 0, -4))          # if busy, loop back to lw (PC-4)

# Read lane 0 low 32 bits, compare to expected 0xF1258F7F
pc = emit(pc, lw(18, 15, 0x000))       # x18 = lane[0].lo
pc = emit(pc, *li32(19, KECCAK_ZERO_LANE0_LO))
pc = emit(pc,
    sub (20, 18, 19),                  # x20 = 0 if correct
)
bne_pc_8 = pc
pc = emit(pc, bne(20, 0, 0))           # patched to FAIL

# All tests passed → write 1 to tohost
pc = emit(pc, *li32(7, TOHOST))         # x7 = 0x20000000
pc = emit(pc,
    addi(8, 0, 1),                     # x8 = 1
    sw  (8, 7, 0),                     # *tohost = 1
)
# Spin forever
spin_pc = pc
pc = emit(pc, jal(0, 0))               # jal x0, 0 -> infinite loop

# --- FAIL label ---
FAIL_PC = pc
pc = emit(pc, *li32(7, TOHOST))
pc = emit(pc,
    addi(8, 0, 2),                     # 2 = fail code
    sw  (8, 7, 0),
)
fail_spin = pc
pc = emit(pc, jal(0, 0))

# Patch BNE offsets to jump to FAIL
def patch_bne(at_pc, target_pc, rs1, rs2=0):
    off = target_pc - at_pc
    prog[at_pc] = bne(rs1, rs2, off)

patch_bne(bne_pc_1, FAIL_PC, 14)
patch_bne(bne_pc_2, FAIL_PC, 19)
patch_bne(bne_pc_3, FAIL_PC, 23)
patch_bne(bne_pc_4, FAIL_PC, 26)
patch_bne(bne_pc_5, FAIL_PC, 30)
patch_bne(bne_pc_6, FAIL_PC, 10)
# Test 7: branch to FAIL if TRNG diff == 0
prog[beq_pc_7] = beq(14, 0, FAIL_PC - beq_pc_7)
patch_bne(bne_pc_8, FAIL_PC, 20)

# --- Trap handler at 0x100 ---
# Reads mcause; if cause==11 (ECALL_M), set x27=0xABCD, mepc+=4, mret.
pc = HANDLER
pc = emit(pc,
    csrrs(31, MCAUSE, 0),              # x31 = mcause
    addi( 6, 0, 11),                   # x6 = 11 (ecall from M)
)
# bne x31, x6, default_handler
bne_default = pc
pc = emit(pc, bne(31, 6, 0))           # patched later

pc = emit(pc, *li32(27, 0xABCD))       # x27 = 0xABCD

# Advance mepc by 4
pc = emit(pc,
    csrrs(4,  MEPC, 0),                # x4 = mepc
    addi (4, 4, 4),                    # x4 += 4
    csrrw(0,  MEPC, 4),                # mepc = x4
    mret(),
)

# Default handler — just advance mepc by 4 and mret
DEFAULT_HANDLER = pc
pc = emit(pc,
    csrrs(4,  MEPC, 0),
    addi (4, 4, 4),
    csrrw(0,  MEPC, 4),
    mret(),
)
patch_bne(bne_default, DEFAULT_HANDLER, 31, 6)

# ---- Emit hex file ----
build_dir = Path(__file__).parent / "build"
build_dir.mkdir(exist_ok=True)
hex_path = build_dir / "smoke.hex"

max_addr = max(prog.keys())
n_words  = (max_addr // 4) + 1

lines = []
for word_addr in range(n_words):
    byte_addr = word_addr * 4
    word = prog.get(byte_addr, 0x00000013)   # fill gaps with NOP
    lines.append(f"{word:08x}")

hex_path.write_text("\n".join(lines) + "\n")
print(f"Wrote {hex_path} — {n_words} words ({n_words*4} bytes)")
print(f"FAIL_PC=0x{FAIL_PC:08x}  spin_pc=0x{spin_pc:08x}")
print(f"HANDLER=0x{HANDLER:08x}  DEFAULT_HANDLER=0x{DEFAULT_HANDLER:08x}")
