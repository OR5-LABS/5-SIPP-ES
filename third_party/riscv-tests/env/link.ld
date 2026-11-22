/* 5-SIPP-ES riscv-tests link script: code and data in IRAM at 0x0000_0000
   (64 KB; fetched on port A, loaded/stored on port B).  The .tohost section
   sits at the SoC tohost register 0x2000_0000 and is not part of the image. */
OUTPUT_ARCH("riscv")
ENTRY(_start)
SECTIONS
{
  . = 0x00000000;
  .text.init : { *(.text.init) }
  . = ALIGN(0x40);
  .text : { *(.text) *(.text.*) }
  . = ALIGN(0x40);
  .data : { *(.data) *(.data.*) *(.sdata*) *(.rodata*) *(.srodata*) }
  .bss : { *(.bss) *(.bss.*) *(.sbss*) *(COMMON) }
  _end = .;
  ASSERT(_end <= 0x10000, "test image does not fit in the 64 KB 5-SIPP-ES IRAM")
  . = 0x20000000;
  .tohost : { *(.tohost) }
}
