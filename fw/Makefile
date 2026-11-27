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
	python3 -c 'import sys; d=open("firmware.bin","rb").read(); d+=b"\x00"*((4-len(d)%4)%4); print("\n".join(f"{int.from_bytes(d[i:i+4],\"little\"):08x}" for i in range(0,len(d),4)))' > $@

clean:
	rm -f firmware.elf firmware.bin firmware.hex
