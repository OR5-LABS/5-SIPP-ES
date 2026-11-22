/* ============================================================================
 * start.S — Five-SIPP-ES reset/boot code for FreeRTOS.
 *   - initialise gp (global pointer) and sp (boot stack)
 *   - copy .data from IRAM LMA to DRAM VMA
 *   - zero .bss
 *   - point mtvec at the FreeRTOS trap handler (direct mode)
 *   - call main()
 * ==========================================================================*/

    .section .text.init, "ax"
    .global _start
    .align 2
_start:
    /* Mask all interrupts until the scheduler enables them. */
    csrw    mie, zero
    csrw    mstatus, zero

    /* Set up the global pointer (norelax so gp itself isn't gp-relaxed). */
.option push
.option norelax
    la      gp, __global_pointer$
.option pop

    /* Boot stack. */
    la      sp, __boot_stack_top

    /* ---- Copy .data: from _sidata (IRAM) to _sdata.._edata (DRAM) ---- */
    la      a0, _sidata
    la      a1, _sdata
    la      a2, _edata
1:
    bgeu    a1, a2, 2f
    lw      t0, 0(a0)
    sw      t0, 0(a1)
    addi    a0, a0, 4
    addi    a1, a1, 4
    j       1b
2:

    /* ---- Zero .bss ---- */
    la      a0, _sbss
    la      a1, _ebss
3:
    bgeu    a0, a1, 4f
    sw      zero, 0(a0)
    addi    a0, a0, 4
    j       3b
4:

    /* ---- Install the FreeRTOS trap handler (direct mode: low 2 bits = 0) ---- */
    la      t0, freertos_risc_v_trap_handler
    csrw    mtvec, t0

    /* ---- Jump to C ---- */
    call    main

    /* main() should never return; park if it does. */
hang:
    wfi
    j       hang
