/* ============================================================================
 * five_sipp_es_bsp.c — Board support for 5-SIPP-ES: UART console, GPIO, exit, and the
 * FreeRTOS application hook functions.
 * ==========================================================================*/
#include "five_sipp_es_bsp.h"
#include "FreeRTOS.h"
#include "task.h"

/* ---------------------------------------------------------------------------
 * Freestanding libc shims.  We build with -nostdlib, but FreeRTOS (and GCC's
 * own codegen) call these.  Simple, correct, byte-wise implementations.
 * -------------------------------------------------------------------------*/
void *memset(void *dst, int c, size_t n)
{
    unsigned char *d = (unsigned char *)dst;
    while (n--) { *d++ = (unsigned char)c; }
    return dst;
}
void *memcpy(void *dst, const void *src, size_t n)
{
    unsigned char *d = (unsigned char *)dst;
    const unsigned char *s = (const unsigned char *)src;
    while (n--) { *d++ = *s++; }
    return dst;
}
void *memmove(void *dst, const void *src, size_t n)
{
    unsigned char *d = (unsigned char *)dst;
    const unsigned char *s = (const unsigned char *)src;
    if (d < s) {
        while (n--) { *d++ = *s++; }
    } else {
        d += n; s += n;
        while (n--) { *--d = *--s; }
    }
    return dst;
}
int memcmp(const void *a, const void *b, size_t n)
{
    const unsigned char *pa = (const unsigned char *)a;
    const unsigned char *pb = (const unsigned char *)b;
    while (n--) {
        if (*pa != *pb) { return (int)*pa - (int)*pb; }
        pa++; pb++;
    }
    return 0;
}

/* ---------------------------------------------------------------------------
 * UART.  The 5-SIPP-ES UART TX register is at UART_BASE+0; writing a byte pushes it
 * into the shift register.  Status bit0 = tx_busy.  We poll tx_busy so bytes
 * don't clobber each other.  (In sim the UART also mirrors each TX byte to the
 * $write console, which is what the testbench transcript captures.)
 * -------------------------------------------------------------------------*/
void bsp_uart_putc(char c)
{
    /* Wait until the transmitter is idle (status bit0 == 0). */
    while (MMIO8(FIVE_SIPP_ES_UART_BASE + UART_STATUS) & 0x1u) {
        /* spin */
    }
    MMIO8(FIVE_SIPP_ES_UART_BASE + UART_TXDATA) = (uint8_t)c;
}

void bsp_puts(const char *s)
{
    while (*s) {
        bsp_uart_putc(*s++);
    }
}

void bsp_put_dec(uint32_t v)
{
    char buf[10];
    int  i = 0;
    if (v == 0) {
        bsp_uart_putc('0');
        return;
    }
    while (v > 0) {
        buf[i++] = (char)('0' + (v % 10u));
        v /= 10u;
    }
    while (i > 0) {
        bsp_uart_putc(buf[--i]);
    }
}

void bsp_put_hex(uint32_t v)
{
    static const char hexd[] = "0123456789abcdef";
    int i;
    bsp_uart_putc('0');
    bsp_uart_putc('x');
    for (i = 28; i >= 0; i -= 4) {
        bsp_uart_putc(hexd[(v >> i) & 0xFu]);
    }
}

/* ---------------------------------------------------------------------------
 * GPIO.
 * -------------------------------------------------------------------------*/
void bsp_gpio_init_out(uint32_t mask)
{
    MMIO32(FIVE_SIPP_ES_GPIO_BASE + GPIO_DIR) = mask;   /* 1 = output */
}
void bsp_gpio_set(uint32_t mask)    { MMIO32(FIVE_SIPP_ES_GPIO_BASE + GPIO_SET) = mask; }
void bsp_gpio_clr(uint32_t mask)    { MMIO32(FIVE_SIPP_ES_GPIO_BASE + GPIO_CLR) = mask; }
void bsp_gpio_toggle(uint32_t mask) { MMIO32(FIVE_SIPP_ES_GPIO_BASE + GPIO_TGL) = mask; }
uint32_t bsp_gpio_read(void)        { return MMIO32(FIVE_SIPP_ES_GPIO_BASE + GPIO_IN); }

/* ---------------------------------------------------------------------------
 * Exit / tohost handshake.
 * -------------------------------------------------------------------------*/
void bsp_exit(uint32_t code)
{
    /* Flush any UART byte in flight so the last transcript line completes. */
    while (MMIO8(FIVE_SIPP_ES_UART_BASE + UART_STATUS) & 0x1u) { }
    MMIO32(FIVE_SIPP_ES_TOHOST_ADDR) = code;
    for (;;) {
        __asm volatile ("wfi");
    }
}

/* ---------------------------------------------------------------------------
 * NEGATIVE CONTROL: when DEMO_NO_TICK is defined we provide a STRONG override
 * of the port's (weak) vPortSetupTimerInterrupt() that leaves mtimecmp at its
 * reset value of 0xFFFF...F.  mtime never reaches it, so MTIP never asserts and
 * NO preemptive tick interrupt ever fires.  Cooperative blocking still works,
 * but a running non-yielding task can never be preempted -> the consumer
 * starves and no interleaved transcript / PASS is produced.  This isolates the
 * timer tick as the thing that makes the multitasking preemptive.
 * -------------------------------------------------------------------------*/
#ifdef DEMO_NO_TICK
void vPortSetupTimerInterrupt(void)
{
    /* Deliberately do nothing: mtimecmp stays at 0xFFFFFFFFFFFFFFFF so the
     * machine timer interrupt is never raised. */
}
#endif

/* ---------------------------------------------------------------------------
 * FreeRTOS application hooks.
 * -------------------------------------------------------------------------*/
void vApplicationMallocFailedHook(void)
{
    bsp_puts("\n[FATAL] malloc failed\n");
    bsp_exit(2);   /* 2 => FAIL sentinel */
}

void vApplicationStackOverflowHook(TaskHandle_t xTask, char *pcTaskName)
{
    (void)xTask;
    bsp_puts("\n[FATAL] stack overflow in task ");
    bsp_puts(pcTaskName);
    bsp_uart_putc('\n');
    bsp_exit(2);
}

/* configSUPPORT_STATIC_ALLOCATION == 1 requires this to provide the Idle task
 * memory.  Static allocation avoids any heap use for the idle/timer tasks. */
void vApplicationGetIdleTaskMemory(StaticTask_t **ppxIdleTaskTCBBuffer,
                                   StackType_t  **ppxIdleTaskStackBuffer,
                                   uint32_t      *pulIdleTaskStackSize)
{
    static StaticTask_t xIdleTCB;
    static StackType_t  uxIdleStack[configMINIMAL_STACK_SIZE];
    *ppxIdleTaskTCBBuffer   = &xIdleTCB;
    *ppxIdleTaskStackBuffer = uxIdleStack;
    *pulIdleTaskStackSize   = configMINIMAL_STACK_SIZE;
}

#if ( configUSE_TIMERS == 1 )
void vApplicationGetTimerTaskMemory(StaticTask_t **ppxTimerTaskTCBBuffer,
                                    StackType_t  **ppxTimerTaskStackBuffer,
                                    uint32_t      *pulTimerTaskStackSize)
{
    static StaticTask_t xTimerTCB;
    static StackType_t  uxTimerStack[configTIMER_TASK_STACK_DEPTH];
    *ppxTimerTaskTCBBuffer   = &xTimerTCB;
    *ppxTimerTaskStackBuffer = uxTimerStack;
    *pulTimerTaskStackSize   = configTIMER_TASK_STACK_DEPTH;
}
#endif
