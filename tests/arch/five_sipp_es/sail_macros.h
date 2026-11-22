// sail_macros.h
// 5-SIPP-ES replacement for the framework's Sail overrides.
//
// When riscv_arch_test.h builds the reference (non self-check) ELF it pulls in
// sail_macros.h, which replaces the DUT's RVMODEL_* macros with Sail/HTIF ones
// so the expected signature can be produced by the Sail model.  5-SIPP-ES produces
// its reference signature on its own RTL instead (see run_arch_test.sh), so the
// DUT macros in rvmodel_macros.h must stay in place for both builds.  This shim
// sits ahead of the vendored tests/env directory on the include path and keeps
// them there.
//
// SPDX-License-Identifier: Apache-2.0

#ifndef _SAIL_MACROS_H
#define _SAIL_MACROS_H
#endif // _SAIL_MACROS_H
