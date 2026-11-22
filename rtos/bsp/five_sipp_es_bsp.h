/* ============================================================================
 * five_sipp_es_bsp.h — Board support package for the 5-SIPP-ES RV32IMAC MCU.
 * ==========================================================================*/
#ifndef FIVE_SIPP_ES_BSP_H
#define FIVE_SIPP_ES_BSP_H

#include <stdint.h>
#include <stddef.h>

/* ---- Memory-mapped peripheral bases (see rtl/soc/five_sipp_es_soc.sv) ---- */
#define FIVE_SIPP_ES_CLINT_BASE     0x02000000UL
#define FIVE_SIPP_ES_MTIMECMP_BASE  0x02004000UL
#define FIVE_SIPP_ES_MTIME_BASE     0x0200BFF8UL
#define FIVE_SIPP_ES_UART_BASE      0x10000000UL
#define FIVE_SIPP_ES_GPIO_BASE      0x11000000UL
#define FIVE_SIPP_ES_TOHOST_ADDR    0x20000000UL

/* ---- UART register offsets ---- */
#define UART_TXDATA   0x0   /* W: byte to transmit */
#define UART_STATUS   0x0   /* R: bit0 tx_busy, bit1 rx_ready, bit2 tx_empty */
#define UART_RXDATA   0x4   /* R: received byte */

/* ---- GPIO register offsets ---- */
#define GPIO_OUT      0x00
#define GPIO_IN       0x04
#define GPIO_DIR      0x08
#define GPIO_SET      0x0C
#define GPIO_CLR      0x10
#define GPIO_TGL      0x14

#define MMIO8(a)   (*(volatile uint8_t  *)(a))
#define MMIO32(a)  (*(volatile uint32_t *)(a))

/* ---- Console ---- */
void    bsp_uart_putc(char c);
void    bsp_puts(const char *s);
void    bsp_put_dec(uint32_t v);      /* unsigned decimal */
void    bsp_put_hex(uint32_t v);      /* 0x-prefixed 8-digit hex */

/* ---- GPIO ---- */
void    bsp_gpio_init_out(uint32_t mask);   /* set DIR bits = outputs */
void    bsp_gpio_set(uint32_t mask);
void    bsp_gpio_clr(uint32_t mask);
void    bsp_gpio_toggle(uint32_t mask);
uint32_t bsp_gpio_read(void);

/* ---- Halt: write the riscv-tests tohost handshake and spin.
 *      code==1 => PASS to the testbench, anything else => FAIL. ---- */
void    bsp_exit(uint32_t code) __attribute__((noreturn));

#endif /* FIVE_SIPP_ES_BSP_H */
