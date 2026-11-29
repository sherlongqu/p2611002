#ifndef DDR3_TEST_H
#define DDR3_TEST_H

#include <stdint.h>

#define DDR3_BASE   0x80000000u
#define DDR3_STATUS (*(volatile uint32_t *)0x10000020u)

#define DDR3_PATTERNS 6u

uint32_t ddr3_pattern(uint32_t kind, uint32_t index);
int      ddr3_is_ready(void);
int      ddr3_test_one(uint32_t words, uint32_t kind);
int      ddr3_run_selftest(uint32_t words_to_test);

#endif
