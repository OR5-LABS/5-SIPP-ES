"""Shared minimal RV32IMAC hand-assembler used by the peripheral test builders.

Provides the instruction encoders, li32 pseudo-op, and a tiny Prog helper that
accumulates word-addressed instructions and emits a $readmemh-compatible hex
image (unfilled words become NOP 0x00000013).
"""

from pathlib import Path

def _u32(x): return x & 0xFFFFFFFF
def _imm12(x): return x & 0xFFF

def R(f7, rs2, rs1, f3, rd, op):
    return _u32((f7 << 25)|(rs2 << 20)|(rs1 << 15)|(f3 << 12)|(rd << 7)|op)
def I(imm, rs1, f3, rd, op):
    return _u32((_imm12(imm) << 20)|(rs1 << 15)|(f3 << 12)|(rd << 7)|op)
def S(imm, rs2, rs1, f3, op):
    imm &= 0xFFF
    return _u32(((imm >> 5) << 25)|(rs2 << 20)|(rs1 << 15)|(f3 << 12)|((imm & 0x1F) << 7)|op)
def B(imm, rs2, rs1, f3, op):
    imm &= 0x1FFE
    return _u32(((imm >> 12 & 1) << 31)|(((imm >> 5) & 0x3F) << 25)|(rs2 << 20)|(rs1 << 15)|
                (f3 << 12)|(((imm >> 1) & 0xF) << 8)|(((imm >> 11) & 1) << 7)|op)
def U(imm, rd, op): return _u32((imm & 0xFFFFF000)|(rd << 7)|op)
def J(imm, rd, op):
    imm &= 0x1FFFFE
    return _u32(((imm >> 20 & 1) << 31)|(((imm >> 1) & 0x3FF) << 21)|(((imm >> 11) & 1) << 20)|
                (((imm >> 12) & 0xFF) << 12)|(rd << 7)|op)

def addi(rd, rs1, imm): return I(imm, rs1, 0b000, rd, 0b0010011)
def andi(rd, rs1, imm): return I(imm, rs1, 0b111, rd, 0b0010011)
def ori (rd, rs1, imm): return I(imm, rs1, 0b110, rd, 0b0010011)
def slli(rd, rs1, sh):  return I(sh & 0x1F, rs1, 0b001, rd, 0b0010011)
def srli(rd, rs1, sh):  return I(sh & 0x1F, rs1, 0b101, rd, 0b0010011)
def add (rd, rs1, rs2): return R(0, rs2, rs1, 0b000, rd, 0b0110011)
def sub (rd, rs1, rs2): return R(0b0100000, rs2, rs1, 0b000, rd, 0b0110011)
def and_(rd, rs1, rs2): return R(0, rs2, rs1, 0b111, rd, 0b0110011)
def or_ (rd, rs1, rs2): return R(0, rs2, rs1, 0b110, rd, 0b0110011)
def xor (rd, rs1, rs2): return R(0, rs2, rs1, 0b100, rd, 0b0110011)
def lui (rd, imm):      return U(imm, rd, 0b0110111)
def lw  (rd, rs1, imm): return I(imm, rs1, 0b010, rd, 0b0000011)
def lbu (rd, rs1, imm): return I(imm, rs1, 0b100, rd, 0b0000011)
def sw  (rs2, rs1, imm):return S(imm, rs2, rs1, 0b010, 0b0100011)
def sb  (rs2, rs1, imm):return S(imm, rs2, rs1, 0b000, 0b0100011)
def beq (rs1, rs2, imm):return B(imm, rs2, rs1, 0b000, 0b1100011)
def bne (rs1, rs2, imm):return B(imm, rs2, rs1, 0b001, 0b1100011)
def blt (rs1, rs2, imm):return B(imm, rs2, rs1, 0b100, 0b1100011)
def bge (rs1, rs2, imm):return B(imm, rs2, rs1, 0b101, 0b1100011)
def bltu(rs1, rs2, imm):return B(imm, rs2, rs1, 0b110, 0b1100011)
def jal (rd, imm):      return J(imm, rd, 0b1101111)
def csrrw(rd, csr, rs1):return I(csr, rs1, 0b001, rd, 0b1110011)
def csrrs(rd, csr, rs1):return I(csr, rs1, 0b010, rd, 0b1110011)
def csrrsi(rd, csr, imm):return I(csr, imm & 0x1F, 0b110, rd, 0b1110011)
def mret():             return I(0x302, 0, 0b000, 0, 0b1110011)
def wfi():              return I(0x105, 0, 0b000, 0, 0b1110011)
def nop():              return addi(0, 0, 0)

def li32(rd, imm32):
    imm32 &= 0xFFFFFFFF
    lo = imm32 & 0xFFF
    hi = (imm32 - (lo if lo < 0x800 else lo - 0x1000)) & 0xFFFFFFFF
    lo_s = lo if lo < 0x800 else lo - 0x1000
    return [lui(rd, hi), addi(rd, rd, lo_s)]


class Prog:
    """Word-addressed instruction accumulator."""
    def __init__(self):
        self.prog = {}

    def emit(self, addr, *ins):
        for i in ins:
            self.prog[addr] = i
            addr += 4
        return addr

    def patch(self, addr, word):
        self.prog[addr] = word

    def write_hex(self, path):
        path = Path(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        max_addr = max(self.prog.keys())
        n_words = (max_addr // 4) + 1
        lines = [f"{self.prog.get(wa * 4, 0x00000013):08x}" for wa in range(n_words)]
        path.write_text("\n".join(lines) + "\n")
        return n_words
