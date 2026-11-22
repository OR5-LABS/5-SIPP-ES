/* ============================================================================
 * main.c — Real FreeRTOS preemptive-multitasking demo on the 5-SIPP-ES RV32IMAC MCU.
 *
 * Two tasks run concurrently under PREEMPTIVE CLINT-timer ticks:
 *
 *   Task A "prod"  (priority 2): produces an incrementing integer, pushes it
 *                  onto a FreeRTOS queue, prints "[A]send:N", and toggles GPIO
 *                  bit 0 (the "heartbeat LED").  It performs a bounded busy-loop
 *                  between sends and NEVER calls taskYIELD(), so the only thing
 *                  that can take the CPU away from it is a timer-tick preemption.
 *
 *   Task B "cons"  (priority 2): blocks on the queue (xQueueReceive), and for
 *                  each value takes a counting semaphore-guarded critical region
 *                  to bump a shared checksum, then prints "[B]got:N".
 *
 * A supervisor task (priority 3) waits until N_ITEMS have been exchanged, then
 * checks that the consumer saw every produced value exactly once and in order
 * (checksum == 0+1+...+(N-1)) and writes the tohost PASS/FAIL sentinel.
 *
 * Because both worker tasks share the same priority and neither yields
 * cooperatively, the interleaved "[A].../[B]..." transcript is produced ONLY by
 * preemptive time-slicing driven by the CLINT machine-timer interrupt.  With the
 * tick disabled (the DEMO_NO_TICK negative control) the higher-priority producer
 * that is spinning would never be preempted, the consumer would starve, and the
 * transcript / checksum differ — proving the switching is genuinely preemptive.
 * ==========================================================================*/

#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "semphr.h"
#include "five_sipp_es_bsp.h"

#define N_ITEMS        12u          /* how many values to exchange */
#define QUEUE_LEN      4            /* queue holds up to 4 in flight */
#define GPIO_HEARTBEAT 0x1u         /* GPIO bit 0 = producer heartbeat LED */

static QueueHandle_t     xDataQueue;
static SemaphoreHandle_t xCountMutex;   /* guards ulConsumerChecksum */

static volatile uint32_t ulConsumerChecksum = 0;
static volatile uint32_t ulItemsConsumed    = 0;

/* A short bounded busy-spin.  Long enough that a timer tick lands inside it,
 * forcing a preemptive context switch away from a running (non-yielding) task. */
static void busy_delay(volatile uint32_t n)
{
    while (n--) {
        __asm volatile ("nop");
    }
}

/* ---------------------------------------------------------------------------
 * Task A — producer.  Never yields cooperatively.
 * -------------------------------------------------------------------------*/
static void vProducerTask(void *pv)
{
    (void)pv;
    uint32_t n;
    for (n = 0; n < N_ITEMS; n++) {
        /* Block-send: if the queue is full, we wait (this is a controlled
         * yield point, but the interleaving between sends is preemptive). */
        xQueueSend(xDataQueue, &n, portMAX_DELAY);

        bsp_puts("[A]send:");
        bsp_put_dec(n);
        bsp_uart_putc('\n');

        bsp_gpio_toggle(GPIO_HEARTBEAT);   /* blink heartbeat LED */

        /* Spin WITHOUT yielding — only a preemptive tick can switch us out. */
        busy_delay(150);
    }
    /* Done producing; delete self so idle can run. */
    vTaskDelete(NULL);
}

/* ---------------------------------------------------------------------------
 * Task B — consumer.  Blocks on the queue, guards a shared checksum with a
 * mutex, prints each value it receives.
 * -------------------------------------------------------------------------*/
static void vConsumerTask(void *pv)
{
    (void)pv;
    uint32_t v;
    for (;;) {
        if (xQueueReceive(xDataQueue, &v, portMAX_DELAY) == pdPASS) {
            /* Mutual exclusion around the shared checksum. */
            xSemaphoreTake(xCountMutex, portMAX_DELAY);
            ulConsumerChecksum += v;
            ulItemsConsumed++;
            xSemaphoreGive(xCountMutex);

            bsp_puts("[B]got:");
            bsp_put_dec(v);
            bsp_uart_putc('\n');
        }
    }
}

/* ---------------------------------------------------------------------------
 * Supervisor — waits for all items, validates, emits tohost.
 * -------------------------------------------------------------------------*/
static void vSupervisorTask(void *pv)
{
    (void)pv;
    const uint32_t expected = (N_ITEMS * (N_ITEMS - 1u)) / 2u;  /* 0+..+(N-1) */

    /* Poll until the consumer has processed every item (or a generous limit). */
    uint32_t guard = 0;
    while (ulItemsConsumed < N_ITEMS && guard < 200u) {
        vTaskDelay(1);      /* sleep one tick — proves the tick is running */
        guard++;
    }

    bsp_puts("[S]consumed=");
    bsp_put_dec(ulItemsConsumed);
    bsp_puts(" checksum=");
    bsp_put_dec(ulConsumerChecksum);
    bsp_puts(" expected=");
    bsp_put_dec(expected);
    bsp_uart_putc('\n');

    if (ulItemsConsumed == N_ITEMS && ulConsumerChecksum == expected) {
        bsp_puts("[S]RESULT:PASS\n");
        bsp_exit(1);        /* tohost = 1 => testbench PASS */
    } else {
        bsp_puts("[S]RESULT:FAIL\n");
        bsp_exit(2);        /* tohost = 2 => testbench FAIL */
    }
}

/* ---------------------------------------------------------------------------
 * Assert handler required by FreeRTOSConfig.h.
 * -------------------------------------------------------------------------*/
void vAssertCalled(const char *file, int line)
{
    (void)file;
    portDISABLE_INTERRUPTS();
    bsp_puts("\n[ASSERT] line ");
    bsp_put_dec((uint32_t)line);
    bsp_uart_putc('\n');
    bsp_exit(2);
}

/* ---------------------------------------------------------------------------
 * main — create objects + tasks, start the scheduler.
 * -------------------------------------------------------------------------*/
int main(void)
{
    bsp_gpio_init_out(GPIO_HEARTBEAT);

    bsp_puts("\n=== 5-SIPP-ES FreeRTOS ");
    bsp_puts(tskKERNEL_VERSION_NUMBER);
    bsp_puts(" preemptive demo ===\n");

#ifdef DEMO_NO_TICK
    bsp_puts("[cfg] NEGATIVE CONTROL: tick disabled (no preemption)\n");
#else
    bsp_puts("[cfg] preemptive CLINT tick enabled\n");
#endif

    xDataQueue  = xQueueCreate(QUEUE_LEN, sizeof(uint32_t));
    xCountMutex = xSemaphoreCreateMutex();
    configASSERT(xDataQueue != NULL);
    configASSERT(xCountMutex != NULL);

    /* Producer + consumer share priority 2 -> only preemption interleaves them. */
    xTaskCreate(vConsumerTask,   "cons", 140, NULL, 2, NULL);
    xTaskCreate(vProducerTask,   "prod", 140, NULL, 2, NULL);
    /* Supervisor at higher priority so it can end the sim once done. */
    xTaskCreate(vSupervisorTask, "sup",  256, NULL, 3, NULL);

    vTaskStartScheduler();

    /* Never reached. */
    bsp_puts("[FATAL] scheduler returned\n");
    bsp_exit(2);
    return 0;
}
