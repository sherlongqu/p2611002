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

static void uart_puthex(uint32_t v) {
    static const char hex[] = "0123456789abcdef";
    uart_putc('0');
    uart_putc('x');
    for (int shift = 28; shift >= 0; shift -= 4) {
        uart_putc(hex[(v >> shift) & 0xFu]);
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
        /* Staged scan: every pattern over 4 KB, 256 KB and 4 MB.  Small sizes
           catch wiring/decode problems quickly, the 4 MB stage crosses DRAM
           rows and banks.  One character per (size, pattern) keeps the console
           short: '.' pass, 'F' followed by the failure code. */
        static const uint32_t sizes[3]      = { 1024u, 65536u, 1048576u };
        static const char    *size_names[3] = { "4KB", "256KB", "4MB" };
        uint32_t total = 0;
        uint32_t failed = 0;

        uart_puts("DDR3 scan (write/read back, 6 patterns per size)\r\n");
        for (uint32_t s = 0; s < 3u; s++) {
            uart_puts("  ");
            uart_puts(size_names[s]);
            uart_puts(": ");
            for (uint32_t k = 0; k < DDR3_PATTERNS; k++) {
                int rc = ddr3_test_one(sizes[s], k);
                total++;
                if (rc == 0) {
                    uart_putc('.');
                } else {
                    failed++;
                    uart_putc('F');
                    uart_puthex((uint32_t)rc);
                }
            }
            uart_puts("\r\n");
        }

        /* Whole-range address walk: one probe word every 16 KB, so all 65536
           pages of the 1 GB are checked for decode faults. */
        uart_puts("  1GB walk: ");
        {
            int rc = ddr3_walk_range(16384u);
            total++;
            if (rc == 0) {
                uart_putc('.');
            } else {
                failed++;
                uart_putc('F');
                uart_puthex((uint32_t)rc);
            }
        }
        uart_puts("\r\n");

#ifdef DDR3_FULL_DENSE
        /* Deliberate, long-running option: dense march over the full 1 GB with
           every pattern.  At the current single-beat bus throughput this needs
           hours, so it is opt-in via -DDDR3_FULL_DENSE. */
        uart_puts("  1GB dense march (slow): ");
        for (uint32_t k = 0; k < DDR3_PATTERNS; k++) {
            int rc = ddr3_test_one(DDR3_SIZE >> 2, k);
            total++;
            if (rc == 0) {
                uart_putc('.');
            } else {
                failed++;
                uart_putc('F');
                uart_puthex((uint32_t)rc);
            }
        }
        uart_puts("\r\n");
#endif

        if (failed == 0u) {
            uart_puts("DDR3: PASS ");
        } else {
            uart_puts("DDR3: FAIL ");
        }
        uart_puthex(total - failed);
        uart_puts("/");
        uart_puthex(total);
        uart_puts("\r\n");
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
