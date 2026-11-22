/* ============================================================================
 * five_sipp_es.ld — Linker script for the 5-SIPP-ES RV32IMAC MCU running FreeRTOS.
 *
 * 5-SIPP-ES memory map (see rtl/soc/five_sipp_es_soc.sv):
 *   IRAM  0x0000_0000 .. 0x0000_FFFF  (64 KB) — code + rodata + .data LMA
 *   DRAM  0x8000_0000 .. 0x8000_FFFF  (64 KB) — .data VMA, .bss, heap, stacks
 *
 * The testbench $readmemh's the whole image into IRAM starting at word 0, so
 * every section's LOAD address (LMA) must live inside IRAM.  Writable data is
 * placed (VMA) in DRAM; start.S copies .data from its IRAM LMA to DRAM and
 * zeroes .bss at boot.
 * ==========================================================================*/

OUTPUT_ARCH( "riscv" )
ENTRY( _start )

MEMORY
{
    IRAM (rx)  : ORIGIN = 0x00000000, LENGTH = 64K
    DRAM (rwx) : ORIGIN = 0x80000000, LENGTH = 64K
}

/* Boot stack (used by main() before the scheduler starts, then repurposed as
 * the FreeRTOS interrupt stack if configISR_STACK_SIZE_WORDS is not used).
 * We DO use configISR_STACK_SIZE_WORDS, so this stack is just for main/boot. */
__boot_stack_size = 0x800;   /* 2 KB */

SECTIONS
{
    /* ---- Code + read-only data: live in IRAM ---- */
    .text 0x00000000 :
    {
        KEEP(*(.text.init))          /* _start must be first */
        *(.text.startup)
        *(.text .text.*)
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
        . = ALIGN(4);
    } > IRAM

    /* ---- Initialised data: VMA in DRAM, LMA auto-follows .text in IRAM ---- */
    .data :
    {
        _sdata = .;
        __global_pointer$ = . + 0x400;
        *(.data .data.*)
        *(.sdata .sdata.*)
        . = ALIGN(4);
        _edata = .;
    } > DRAM AT> IRAM

    /* LMA of the .data initialiser image in IRAM (used by start.S). */
    _sidata = LOADADDR(.data);

    /* ---- Zero-initialised data: VMA in DRAM, no LMA ---- */
    .bss (NOLOAD) :
    {
        _sbss = .;
        *(.bss .bss.*)
        *(.sbss .sbss.*)
        *(COMMON)
        . = ALIGN(4);
        _ebss = .;
    } > DRAM

    /* ---- Boot stack + heap region markers at top of DRAM ---- */
    . = ALIGN(16);
    _end = .;                          /* start of free DRAM (heap if needed) */
    PROVIDE( end = . );

    .stack (NOLOAD) :
    {
        . = ALIGN(16);
        . = . + __boot_stack_size;
        . = ALIGN(16);
        __boot_stack_top = .;
    } > DRAM

    /* Sanity: make sure everything that must fit in IRAM actually does. */
    _iram_used = LOADADDR(.data) + SIZEOF(.data);
    ASSERT( _iram_used <= 0x00010000, "ERROR: image overflows 64 KB IRAM" )
}
