// rvmodel_macros.h
// riscv-arch-test target (DUT) macros for the 5-SIPP-ES SoC.
//
// Memory map used here (see rtl/soc/five_sipp_es_soc.sv):
//   0x1000_0000  UART   -- byte write = TX data, byte read = status (bit0 = busy)
//   0x2000_0000  tohost -- the testbench stops the simulation on the first write
//   0x2000_2000  SW interrupt inject (bit k pulses PLIC source id k+3)
//   0x0200_0000  CLINT MSIP
//
// SPDX-License-Identifier: Apache-2.0

#ifndef _RVMODEL_MACROS_H
#define _RVMODEL_MACROS_H

// tohost is a write-only SoC register, not a memory word, so the model needs
// no data of its own next to the signature.
#define RVMODEL_DATA_SECTION

##### TERMINATION #####

// The 5-SIPP-ES testbench stops the simulation on the first write to the tohost
// register at 0x2000_0000 and reports the value written: 1 is a pass, anything
// else a failure.  The self loop after the store is never reached in
// simulation but keeps the model well defined on hardware.
#define RVMODEL_HALT_PASS   \
  li t0, 0x20000000        ;\
  li t1, 1                 ;\
  sw t1, 0(t0)             ;\
  rvmodel_halt_pass_loop:  ;\
    j rvmodel_halt_pass_loop

#define RVMODEL_HALT_FAIL   \
  li t0, 0x20000000        ;\
  li t1, 3                 ;\
  sw t1, 0(t0)             ;\
  rvmodel_halt_fail_loop:  ;\
    j rvmodel_halt_fail_loop

##### IO #####

// The UART needs no setup: the SoC brings it up at one bit per clock in
// simulation and the runner reads the characters off the transmit port.

// Write a null-terminated string to the UART, one byte at a time, waiting for
// the transmit shift register to drain between bytes (status bit 0 = busy).
// Only _R1, _R2, _R3 and _STR_PTR may be modified.
#define RVMODEL_IO_WRITE_STR(_R1, _R2, _R3, _STR_PTR) \
  li   _R2, 0x10000000       ; /* UART base */        \
1:                           ;                        \
  lbu  _R1, 0(_STR_PTR)      ; /* next character */   \
  beqz _R1, 3f               ; /* stop at the NUL */  \
2:                           ;                        \
  lbu  _R3, 0(_R2)           ; /* status */           \
  andi _R3, _R3, 1           ; /* bit 0 = tx busy */  \
  bnez _R3, 2b               ;                        \
  sb   _R1, 0(_R2)           ; /* transmit */         \
  addi _STR_PTR, _STR_PTR, 1 ;                        \
  j    1b                    ;                        \
3:

##### Interrupt Latency #####

// Cycles the model may take to deliver an interrupt once it is raised.
#define RVMODEL_INTERRUPT_LATENCY 16
#define RVMODEL_TIMER_INT_SOON_DELAY 10000

##### Machine software interrupts #####

// CLINT MSIP register.
#define RVMODEL_MSIP_ADDRESS 0x02000000

##### Machine external interrupts #####

// 5-SIPP-ES raises a machine external interrupt through its PLIC.  Writing bit 0 of
// the SoC software-inject register at 0x2000_2000 pulses PLIC source id 3,
// whose pending latch holds the request until the handler claims it; clearing
// is therefore done by the claim, and the clear macro only has to stop further
// injections, which the one-cycle pulse already does.
// No vendored test raises interrupts; these definitions exist because the
// framework requires them.
#define RVMODEL_SET_MEXT_INT(_R1, _R2) \
    li _R1, 0x00000001               ;\
    li _R2, 0x20002000               ;\
    sw _R1, 0(_R2)

#define RVMODEL_CLR_MEXT_INT(_R1, _R2) \
    li _R1, 0x00000000               ;\
    li _R2, 0x20002000               ;\
    sw _R1, 0(_R2)

#endif // _RVMODEL_MACROS_H
