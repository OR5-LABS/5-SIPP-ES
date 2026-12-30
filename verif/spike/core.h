// 5-SIPP-ES: what the core has and which differences the specification allows.
#define CORE_PRIV "msu"
#define CORE_PMP 8
#define CORE_IRQ 1
#define CORE_CSR 1
#define CORE_AHEAD 5   // words stored before the instruction retires
#define CORE_WFI 1     // WFI really waits
#define CORE_IRQ2 1    // the bench reports two interrupts in a row
#define CORE_WAIT(...) __VA_ARGS__
static const int extra_csr[10] = {0x141, 0x142, 0x143, 0x105, 0x140, 0x302, 0x303, 0x306, 0x106, 0x344};
#define CORE_EXTRA(...) for (int i = 0; i < 10; i++) { __VA_ARGS__ }
static const char *core_isa() { return "rv32imac_zicsr_zifencei_zicntr_zcb_zbb_svbare"; }
static bool sc_may_fail = false;
static void core_features(Feat &F) {
  F.u = 1; F.s = 1; F.pmp = 1; F.epmp = 0; F.vec = 1; F.dot8 = 1;
  F.rcsr = {0x300, 0x301, 0x302, 0x303, 0x304, 0x305, 0x306, 0x310, 0x340, 0x341, 0x342, 0x343, 0x344, 0xB00, 0xB02, 0xB80, 0xB82, 0xC00, 0xC02, 0xC80, 0xC82, 0xF11, 0xF12, 0xF13, 0xF14, 0xF15,
            0x100, 0x104, 0x105, 0x106, 0x140, 0x141, 0x142, 0x143, 0x144, 0x180, 0x3A0, 0x3A1, 0x3A2, 0x3B0, 0x3B7, 0x3B8, 0x7B0, 0x015, 0x5C0, 0x001, 0x200, 0xFFF};
  F.wcsr = {0x340, 0x341, 0x342, 0x343, 0x340, 0xB02, 0xB82, 0xB00, 0x140, 0x141, 0x142, 0x143, 0x100, 0x104, 0x144, 0x344, 0x306, 0x106, 0x303, 0xF14, 0xC02, 0x3A2, 0x3B8, 0x180};
}
static const char *accept(int csr, u32 d, u32 s, u32 written, Ref &r) {
  bool w = (int)written == csr;
  if (csr == 0x300 && d == 0x1800 && s == 0 && r.pc() == 4) return "mstatus.MPP after reset is not specified";
  if (csr == 0x302 && w && d == (s & 0x3FE)) return "medeleg is WARL: bits of exceptions that cannot come from S or U read 0";
  if (csr == 0x303 && w && d == (s & 0x222)) return "mideleg is WARL";
  if ((csr == 0x306 || csr == 0x106) && w && d == (s & 5)) return "mcounteren, scounteren are WARL: only CY and IR exist";
  if (csr == 0x304 && (w || written == 0x104) && d == (s & 0xAAA)) return "mie is WARL";
  if (csr == 0x300 && (w || written == 0x100) && d == (s & 0x6219AA)) return "mstatus fields are WARL: SUM, MXR, TVM read 0 without address translation";
  int e = csr >= 0x300 ? 0x341 : 0x141, ca = e + 1, tv = e + 2; u32 q = r.word(r.csr(e));
  if (csr == ca && (q & 0x7f) == 0x2f && ((d == 6 && s == 7) || (d == 4 && s == 5)) && (r.csr(tv) & 3)) return "misaligned LR/SC/AMO: misaligned exception instead of access fault (A extension allows both)";
  if (csr == tv && s && r.csr(ca) == 2 && d == 0) return "mtval, stval = 0 for an illegal instruction (allowed)";
  return nullptr; }
static const char *accept_read(u32 csr, u32 d, u32 s, u32 mip) {
  if (csr == 0xB00 || csr == 0xC00 || csr == 0xB80 || csr == 0xC80) return "mcycle counts clock cycles";
  if (csr == 0x344 && d == ((mip & 1) << 7 | (mip >> 1 & 1) << 3 | (mip >> 2 & 1) << 11 | (s & 0x222))) return "mip shows the interrupt lines";
  if ((csr == 0xF12 && d == 0) || (csr == 0xF13 && d == 0x10000)) return "marchid, mimpid are chosen by the implementation";
  if (csr == 0x301 && d == 0x40141105) return "misa.B is not set (Zbb without Zba and Zbs is not B)";
  return nullptr; }
