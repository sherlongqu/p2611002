#include <stdint.h>

#define UART_DATA   (*(volatile uint32_t *)0x10000000u)
#define UART_STATUS (*(volatile uint32_t *)0x10000004u)
#define GPIO_LED    (*(volatile uint32_t *)0x10000010u)

static void uart_putc(char c) {
    while (UART_STATUS & 0x1u) {
    }
    UART_DATA = (uint32_t)(uint8_t)c;
}

static void uart_puts(const char *s) {
    while (*s) {
        uart_putc(*s++);
    }
}

static void delay(volatile uint32_t count) {
    while (count--) {
        __asm__ volatile ("nop");
    }
}

int main(void) {
    uint32_t led_pattern = 0x1u;
    uart_puts("XC7K325T RV32I SoC Booted!\r\n");

    while (1) {
        GPIO_LED = led_pattern;
        led_pattern = (led_pattern == 0x8u) ? 0x1u : (led_pattern << 1);

        if (UART_STATUS & 0x2u) {
            uint32_t rx = UART_DATA;
            if (rx & 0x100u) {
                uart_putc((char)(rx & 0xFFu));
            }
        }
        delay(250000u);
    }
    return 0;
}
