#ifndef DDR3_TEST_H
#define DDR3_TEST_H

#include <stdint.h>

#define DDR3_BASE   0x80000000u
#define DDR3_SIZE   0x40000000u   /* 1 GB: 2 x MT41K256M16 x16 */
#define DDR3_STATUS (*(volatile uint32_t *)0x10000020u)

#define DDR3_PATTERNS 6u

uint32_t ddr3_pattern(uint32_t kind, uint32_t index);
int      ddr3_is_ready(void);
int      ddr3_test_one(uint32_t words, uint32_t kind);
int      ddr3_walk_range(uint32_t stride_bytes);
int      ddr3_run_selftest(uint32_t words_to_test);

#endif
