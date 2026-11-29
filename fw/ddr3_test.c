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

/*
 * Walk the whole address space, touching one word every `stride_bytes`.
 *
 * A dense 1 GB march is not practical through this bus: every 32-bit access
 * makes the bridge issue a full 256-bit MIG burst, so covering 2^28 words twice
 * would take hundreds of millions of single-beat transactions.  A strided walk
 * still exercises every row/bank/page decode across the full 1 GB, because each
 * probe address differs in the bits the controller uses for those selections.
 *
 * returns 0, -1 if not calibrated, or (6 << 20) | probe_index on failure.
 */
int ddr3_walk_range(uint32_t stride_bytes) {
    volatile uint32_t *ddr = (volatile uint32_t *)DDR3_BASE;
    uint32_t step = stride_bytes >> 2;

    if (step == 0) {
        step = 1;
    }
    if (!ddr3_is_ready()) {
        return -1;
    }

    for (uint32_t a = 0; a < (DDR3_SIZE >> 2); a += step) {
        ddr[a] = DDR3_BASE + (a << 2);
    }
    uint32_t probe = 0;
    for (uint32_t a = 0; a < (DDR3_SIZE >> 2); a += step, probe++) {
        if (ddr[a] != DDR3_BASE + (a << 2)) {
            return (int)((6u << 20) | (probe & 0xFFFFFu));
        }
    }
    return 0;
}

/* Kept for compatibility with the earlier call sites. */
int ddr3_run_selftest(uint32_t words_to_test) {
    return ddr3_test_one(words_to_test, 4u);
}
