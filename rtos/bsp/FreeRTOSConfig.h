/* ============================================================================
 * FreeRTOSConfig.h — FreeRTOS configuration for the 5-SIPP-ES RV32IMAC MCU.
 *
 * Tick source: 5-SIPP-ES CLINT machine timer (mtime @0x0200_BFF8,
 *              mtimecmp @0x0200_4000).  mtime increments every core clock,
 *              so uxTimerIncrementsForOneTick = configCPU_CLOCK_HZ /
 *              configTICK_RATE_HZ = cycles between preemptive ticks.
 *
 * The testbench times out at 50,000 cycles, so the tick period is deliberately
 * short (a few hundred cycles) to fit many preemptive context switches in the
 * available simulation window.
 * ==========================================================================*/
#ifndef FREERTOS_CONFIG_H
#define FREERTOS_CONFIG_H

/* --- 5-SIPP-ES CLINT addresses for the RISC-V port's tick timer --- */
#define configMTIME_BASE_ADDRESS       ( 0x0200BFF8UL )
#define configMTIMECMP_BASE_ADDRESS    ( 0x02004000UL )

/* --- Core / tick --- */
#define configCPU_CLOCK_HZ             ( 1000000UL )   /* nominal */
#define configTICK_RATE_HZ            ( ( TickType_t ) 500 )
/* => 1000000/500 = 2000 core cycles per tick. A tick costs three context switches in this
 * demo (it wakes the supervisor), so a much shorter period would starve the tasks. */

#define configUSE_PREEMPTION           1
#define configUSE_TIME_SLICING         1
#define configUSE_PORT_OPTIMISED_TASK_SELECTION 1
#define configUSE_TICKLESS_IDLE        0

#define configMAX_PRIORITIES           ( 5 )
#define configMINIMAL_STACK_SIZE       ( ( unsigned short ) 90 )    /* words */
#define configMAX_TASK_NAME_LEN        ( 12 )
#define configUSE_16_BIT_TICKS         0
#define configIDLE_SHOULD_YIELD        1

/* --- Memory --- */
#define configSUPPORT_STATIC_ALLOCATION   1
#define configSUPPORT_DYNAMIC_ALLOCATION  1
#define configTOTAL_HEAP_SIZE          ( ( size_t ) ( 4096 ) )
#define configAPPLICATION_ALLOCATED_HEAP  0

/* --- Interrupt stack for the RISC-V port (statically allocated) --- */
#define configISR_STACK_SIZE_WORDS     ( 128 )

/* --- Hooks --- */
#define configUSE_IDLE_HOOK            0
#define configUSE_TICK_HOOK            0
#define configCHECK_FOR_STACK_OVERFLOW 2
#define configUSE_MALLOC_FAILED_HOOK   1
#define configUSE_DAEMON_TASK_STARTUP_HOOK 0

/* --- Software timers off: the demo uses tasks + queue + mutex only, and
 *     dropping the timer daemon task saves its stack/queue (fits the tiny
 *     simulation memory + cycle budget). --- */
#define configUSE_TIMERS               0
#define configTIMER_TASK_PRIORITY      ( configMAX_PRIORITIES - 1 )
#define configTIMER_QUEUE_LENGTH       5
#define configTIMER_TASK_STACK_DEPTH   ( configMINIMAL_STACK_SIZE )

/* --- Synchronisation primitives --- */
#define configUSE_MUTEXES              1
#define configUSE_RECURSIVE_MUTEXES    1
#define configUSE_COUNTING_SEMAPHORES  1
#define configQUEUE_REGISTRY_SIZE      4
#define configUSE_QUEUE_SETS           0

/* --- Co-routines off --- */
#define configUSE_CO_ROUTINES          0
#define configMAX_CO_ROUTINE_PRIORITIES 1

/* --- Runtime / trace off --- */
#define configGENERATE_RUN_TIME_STATS  0
#define configUSE_TRACE_FACILITY       0
#define configUSE_STATS_FORMATTING_FUNCTIONS 0

/* --- API inclusion --- */
#define INCLUDE_vTaskPrioritySet          1
#define INCLUDE_uxTaskPriorityGet         1
#define INCLUDE_vTaskDelete               1
#define INCLUDE_vTaskSuspend              1
#define INCLUDE_vTaskDelayUntil           1
#define INCLUDE_vTaskDelay                1
#define INCLUDE_xTaskGetSchedulerState    1
#define INCLUDE_xTaskGetCurrentTaskHandle 1
#define INCLUDE_uxTaskGetStackHighWaterMark 1
#define INCLUDE_xTaskGetIdleTaskHandle    1

/* --- Assert: on failure, print and halt with FAIL sentinel --- */
extern void vAssertCalled(const char *file, int line);
#define configASSERT( x )   if( ( x ) == 0 ) vAssertCalled( __FILE__, __LINE__ )

#endif /* FREERTOS_CONFIG_H */
