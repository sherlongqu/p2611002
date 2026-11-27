#include "ddr3_test.h"

int ddr3_is_ready(void) {
    return (int)(DDR3_STATUS & 0x1u);
}

int ddr3_run_selftest(uint32_t words_to_test) {
    volatile uint32_t *ddr = (volatile uint32_t *)DDR3_BASE;
    if (!ddr3_is_ready()) {
        return -1;
    }

    for (uint32_t i = 0; i < words_to_test; i++) {
        ddr[i] = 0xA5A50000u ^ (i * 0x01010101u);
    }

    for (uint32_t i = 0; i < words_to_test; i++) {
        uint32_t expected = 0xA5A50000u ^ (i * 0x01010101u);
        if (ddr[i] != expected) {
            return (int)(i + 1);
        }
    }
    return 0;
}
