BITSTREAM ?= build/soc_top.bit

.PHONY: fw sim sim_eth sim_usb mig bit prog flash clean

fw:
	@if command -v riscv64-unknown-elf-gcc >/dev/null 2>&1; then \
		$(MAKE) -C fw; \
	else \
		python3 fw/gen_hex.py; \
	fi

sim: fw
	mkdir -p build
	iverilog -g2012 -DSIMULATION -o build/sim.vvp rtl/*.v tb/tb_soc.v
	vvp build/sim.vvp

sim_eth:
	mkdir -p build
	iverilog -g2012 -DSIMULATION -o build/sim_eth.vvp rtl/eth_crc32.v rtl/eth_mdio.v rtl/eth_rgmii_if.v rtl/eth_mac.v tb/tb_eth_mac.v
	vvp build/sim_eth.vvp

sim_usb:
	mkdir -p build
	iverilog -g2012 -DSIMULATION -o build/sim_usb.vvp rtl/usb_fs_phy.v rtl/usb_ctrl.v tb/tb_usb.v
	vvp build/sim_usb.vvp

mig:
	vivado -mode batch -source scripts/gen_mig_ip.tcl

bit: fw
	vivado -mode batch -source scripts/build_vivado.tcl

prog:
	openFPGALoader -c ch347_jtag $(BITSTREAM)

flash:
	openFPGALoader -c ch347_jtag -f --fpga-part xc7k325tffg676 $(BITSTREAM)

clean:
	rm -rf build
	$(MAKE) -C fw clean
