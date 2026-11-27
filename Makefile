BITSTREAM ?= build/soc_top.bit

.PHONY: fw sim sim_eth sim_usb dts linux_build litex_soc mig bit prog flash clean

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

dts:
	mkdir -p build/linux
	dtc -I dts -O dtb -o build/linux/xc7k325t.dtb dts/xc7k325t_riscv_linux.dts

linux_build:
	./linux/build_opensbi_linux.sh

litex_soc:
	python3 litex/xc7k325t_linux.py --build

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
