/* riscv-arch-test link script for the 5-SIPP-ES SoC.

   Everything lives in the 64 KB IRAM at 0x0000_0000 (instructions are fetched
   on port A, loads/stores go to the same memory on port B), so code, data,
   the signature region and the stack all have to fit in 64 KB.  The core
   resets to 0x0000_0000, so the entry point is placed there.

   SPDX-License-Identifier: Apache-2.0 */

RAM_ORIGIN = 0x00000000;
RAM_LENGTH = 0x00010000;   /* 64 KB IRAM */
TEST_BASE  = 0x00000000;
STACK_SIZE = 0x00000400;
NUM_HARTS  = 1;

OUTPUT_ARCH( "riscv" )
ENTRY(rvtest_entry_point)

MEMORY
{
  ram (rwx) : ORIGIN = RAM_ORIGIN, LENGTH = RAM_LENGTH
}

PROVIDE(__stack_size = STACK_SIZE);
PROVIDE(__num_harts = NUM_HARTS);

SECTIONS
{
  .text.init   TEST_BASE : { *(.text.init) } > ram
  .text.rvtest . : { *(.text.rvtest) *(.text.rvtest.*) } > ram

  . = ALIGN(0x40);
  .rodata . : { *(.rodata) *(.rodata.*) *(.srodata) *(.srodata.*) } > ram
  .data   . : { *(.data) *(.data.*) *(.sdata) *(.sdata.*) } > ram

  . = ALIGN(16);
  .bss . : {
    __bss_start = .;
    *(.sbss) *(.sbss.*) *(.bss) *(.bss.*) *(COMMON)
    . = ALIGN(16);
    __bss_end = .;
  } > ram

  . = ALIGN(16);
  __stack_bottom = .;
  . += __stack_size * __num_harts;
  __stack_top = .;

  . = ALIGN(0x40);
  .text.rvmodel . : { *(.text.rvmodel) *(.text.rvmodel.*) *(.text) *(.text.*) } > ram

  . = ALIGN(4);
  _end = .;

  ASSERT(_end <= ORIGIN(ram) + LENGTH(ram), "arch-test image does not fit in the 64 KB 5-SIPP-ES IRAM")
}
