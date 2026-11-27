#ifndef DDR3_TEST_H
#define DDR3_TEST_H

#include <stdint.h>

#define DDR3_BASE   0x80000000u
#define DDR3_STATUS (*(volatile uint32_t *)0x10000020u)

int ddr3_is_ready(void);
int ddr3_run_selftest(uint32_t words_to_test);

#endif
