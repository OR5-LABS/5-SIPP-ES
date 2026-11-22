// zcb_equiv.h
// Assembler macros that replace every Zcb mnemonic with the 32-bit instruction
// the ratified Zcb specification defines it to be equivalent to.
//
// run_arch_test.sh builds each Zcb test twice from the same vendored source.
// The reference build includes this header and is assembled for a march
// WITHOUT Zcb, so every c.* Zcb mnemonic goes through a macro here and the
// build fails loudly if one is ever missed.  That build runs on the 5-SIPP-ES RTL
// and its signature becomes the expected result for the self-checking build,
// which assembles the real 16-bit Zcb encodings.  The comparison therefore
// asks exactly the question the specification does: does the Zcb instruction
// do the same thing as the base instruction it stands for?
//
// The 32-bit instructions on the reference side are the ones the official
// riscv-tests suites already cover (rv32ui lbu/lhu/lh/sb/sh/andi/xori,
// rv32um mul, rv32uzbb sext.b/sext.h/zext.h), and the 16-bit encodings on the
// self-check side are produced by the assembler, not by this project, so a
// mistake in either the encoding or the behavior of the expander shows up as a
// signature mismatch.
//
// Each macro brackets its instruction with .option norvc so the assembler does
// not compress it straight back into the Zcb form it is standing in for.
//
// SPDX-License-Identifier: Apache-2.0

#ifndef _ZCB_EQUIV_H
#define _ZCB_EQUIV_H

.macro c.lbu rd, addr
  .option push
  .option norvc
  lbu \rd, \addr
  .option pop
.endm

.macro c.lhu rd, addr
  .option push
  .option norvc
  lhu \rd, \addr
  .option pop
.endm

.macro c.lh rd, addr
  .option push
  .option norvc
  lh \rd, \addr
  .option pop
.endm

.macro c.sb rs2, addr
  .option push
  .option norvc
  sb \rs2, \addr
  .option pop
.endm

.macro c.sh rs2, addr
  .option push
  .option norvc
  sh \rs2, \addr
  .option pop
.endm

.macro c.zext.b rd
  .option push
  .option norvc
  andi \rd, \rd, 255
  .option pop
.endm

.macro c.sext.b rd
  .option push
  .option norvc
  sext.b \rd, \rd
  .option pop
.endm

.macro c.zext.h rd
  .option push
  .option norvc
  zext.h \rd, \rd
  .option pop
.endm

.macro c.sext.h rd
  .option push
  .option norvc
  sext.h \rd, \rd
  .option pop
.endm

.macro c.not rd
  .option push
  .option norvc
  xori \rd, \rd, -1
  .option pop
.endm

.macro c.mul rd, rs2
  .option push
  .option norvc
  mul \rd, \rd, \rs2
  .option pop
.endm

#endif // _ZCB_EQUIV_H
