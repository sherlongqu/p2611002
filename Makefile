BITSTREAM ?= build/soc_top.bit

.PHONY: fw sim bit prog flash clean

fw:
	@if command -v riscv64-unknown-elf-gcc >/dev/null 2>&1; then \
		$(MAKE) -C fw; \
	else \
		python3 fw/gen_hex.py; \
	fi

sim: fw
	mkdir -p build
	iverilog -g2012 -o build/sim.vvp rtl/*.v tb/tb_soc.v
	vvp build/sim.vvp

bit: fw
	vivado -mode batch -source scripts/build_vivado.tcl

prog:
	openFPGALoader -c ch347_jtag $(BITSTREAM)

flash:
	openFPGALoader -c ch347_jtag -f --fpga-part xc7k325tffg676 $(BITSTREAM)

clean:
	rm -rf build
	$(MAKE) -C fw clean
