#include <stdint.h>
#include "ddr3_test.h"
#include "eth_driver.h"
#include "usb_driver.h"

#define UART_DATA   (*(volatile uint32_t *)0x10000000u)
#define UART_STATUS (*(volatile uint32_t *)0x10000004u)
#define GPIO_LED    (*(volatile uint32_t *)0x10000010u)

static void uart_putc(char c) {
    while (UART_STATUS & 0x1u) {}
    UART_DATA = (uint32_t)(uint8_t)c;
}

static void uart_puts(const char *s) {
    while (*s) {
        uart_putc(*s++);
    }
}

int main(void) {
    const uint8_t local_mac[6] = {0x02, 0x26, 0x11, 0x00, 0x02, 0x01};
    const uint8_t local_ip[4]  = {192, 168, 1, 100};

    uart_puts("XC7K325T RV32I SoC Booted!\r\n");

    /* MIG asserts init_calib_complete a while after configuration, so checking
       immediately always reported "not calibrated". Wait for it (bounded). */
    for (volatile uint32_t i = 0; i < 5000000u && !ddr3_is_ready(); i++) { }

    if (ddr3_is_ready()) {
        int rc = ddr3_run_selftest(256u);
        uart_puts(rc == 0 ? "DDR3L SelfTest: PASS\r\n" : "DDR3L SelfTest: FAIL\r\n");
    } else {
        uart_puts("DDR3L: Not calibrated\r\n");
    }

    uart_puts("ETH: init\r\n");
    eth_init(1u);
    uart_puts("ETH RGMII MAC Initialized (192.168.1.100)\r\n");

    uart_puts("USB: init\r\n");
    usb_init();
    uart_puts("USB 1.1 Full-Speed Controller Initialized\r\n");

    uint32_t tick = 0;
    uint32_t led  = 1u;
    while (1) {
        eth_poll_and_reply(local_mac, local_ip);
        usb_poll();
        if (++tick >= 200000u) {
            tick = 0;
            GPIO_LED = led;
            led = (led == 0x4u) ? 0x1u : (led << 1);
        }
    }
    return 0;
}
