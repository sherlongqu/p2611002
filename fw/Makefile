CROSS   ?= riscv64-unknown-elf-
CC       = $(CROSS)gcc
OBJCOPY  = $(CROSS)objcopy
CFLAGS   = -march=rv32i -mabi=ilp32 -Os -ffreestanding -nostdlib -Wall -Wextra
LDFLAGS  = -T linker.ld -nostdlib
SRCS     = start.S main.c ddr3_test.c eth_driver.c usb_driver.c

all: firmware.hex

firmware.elf: $(SRCS) linker.ld
	$(CC) $(CFLAGS) $(LDFLAGS) $(SRCS) -o $@

firmware.bin: firmware.elf
	$(OBJCOPY) -O binary $< $@

firmware.hex: firmware.bin
	python3 bin2hex.py

clean:
	rm -f firmware.elf firmware.bin firmware.hex
