// Helpers for the directed RV32C tests.  The test bodies are assembled with
// .option norvc and .option norelax, so every plain mnemonic is a 32-bit
// instruction and the layout (which halfword each instruction starts on) is
// exact.  RVC(...) emits an explicit 16-bit instruction.
#define RVC(insn...) .option push; .option rvc; insn; .option pop

// Same, for a 16-bit Zcb instruction.  The local .option arch makes the
// encoding available whatever the build's -march is, so these tests read the
// same in the 32-bit and the compressed build.
#define ZCB(insn...) .option push; .option arch, +zcb; .option rvc; insn; .option pop

// Word-align (padding with a C.NOP if needed): the next instruction starts
// on the lower half of a word (pc[1] = 0).
#define EVEN_HALF .option push; .option rvc; .balign 4; .option pop

// The next instruction starts on the upper half of a word (pc[1] = 1).
#define ODD_HALF .option push; .option rvc; .balign 4; c.nop; .option pop

// Run-time layout checks, so a test cannot silently lose its point if the
// assembler ever places an instruction differently (clobbers t0, t1).
#define CHECK_ODD(label) \
  la t0, label; andi t0, t0, 3; li t1, 2; bne t0, t1, fail
#define CHECK_EVEN(label) \
  la t0, label; andi t0, t0, 3; bnez t0, fail
