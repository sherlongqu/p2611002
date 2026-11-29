#include "ddr3_test.h"

int ddr3_is_ready(void) {
    return (int)(DDR3_STATUS & 0x1u);
}

/*
 * Data patterns.  Each one is cheap on an RV32I (no multiply needed for the
 * random case) and targets a different failure mode:
 *
 *   0  all zeros      - stuck-at-1 bits
 *   1  all ones       - stuck-at-0 bits
 *   2  0x5555_5555    - adjacent-bit coupling (alternating)
 *   3  0xAAAA_AAAA    - the same, inverted
 *   4  address value  - address aliasing / row/bank decode errors
 *   5  xorshift32     - data-dependent noise, catches crosstalk
 */
uint32_t ddr3_pattern(uint32_t kind, uint32_t index) {
    switch (kind) {
        case 0: return 0x00000000u;
        case 1: return 0xFFFFFFFFu;
        case 2: return 0x55555555u;
        case 3: return 0xAAAAAAAAu;
        case 4: return (uint32_t)DDR3_BASE + (index << 2);
        default: {
            /* xorshift32, deliberately multiply free: RV32I has no hardware
               multiply, and a `*` here would pull in libgcc's __mulsi3 which
               -nostdlib does not link. */
            uint32_t x = index + 0x12345678u;
            x ^= x << 13;
            x ^= x >> 17;
            x ^= x << 5;
            return x;
        }
    }
}

/*
 * Write `words` words with pattern `kind`, read them back and compare.
 *
 * returns 0 on success, -1 if the controller is not calibrated, otherwise
 * (kind << 20) | (index + 1) so the caller can report which pattern failed and
 * at which word.
 */
int ddr3_test_one(uint32_t words, uint32_t kind) {
    volatile uint32_t *ddr = (volatile uint32_t *)DDR3_BASE;

    if (!ddr3_is_ready()) {
        return -1;
    }

    for (uint32_t i = 0; i < words; i++) {
        ddr[i] = ddr3_pattern(kind, i);
    }

    for (uint32_t i = 0; i < words; i++) {
        uint32_t expected = ddr3_pattern(kind, i);
        if (ddr[i] != expected) {
            return (int)((kind << 20) | ((i + 1u) & 0xFFFFFu));
        }
    }
    return 0;
}

/* Kept for compatibility with the earlier call sites. */
int ddr3_run_selftest(uint32_t words_to_test) {
    return ddr3_test_one(words_to_test, 4u);
}
