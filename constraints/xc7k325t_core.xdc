## Xilinx Kintex-7 XC7K325T-2FFG676 Constraints

## 50 MHz onboard active crystal oscillator (Pin G22)
set_property PACKAGE_PIN G22 [get_ports clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports clk_50m]
create_clock -period 20.000 -name clk_50m [get_ports clk_50m]

## TODO: Update the following pins according to your carrier board schematic
## Reset (active low)
# set_property PACKAGE_PIN <PIN> [get_ports rst_n]
# set_property IOSTANDARD LVCMOS33 [get_ports rst_n]

## UART (CH347 /dev/ttyACM0)
# set_property PACKAGE_PIN <PIN> [get_ports uart_tx]
# set_property IOSTANDARD LVCMOS33 [get_ports uart_tx]
# set_property PACKAGE_PIN <PIN> [get_ports uart_rx]
# set_property IOSTANDARD LVCMOS33 [get_ports uart_rx]

## User LEDs
# set_property PACKAGE_PIN <PIN> [get_ports {led[0]}]
# set_property PACKAGE_PIN <PIN> [get_ports {led[1]}]
# set_property PACKAGE_PIN <PIN> [get_ports {led[2]}]
# set_property PACKAGE_PIN <PIN> [get_ports {led[3]}]
# set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]

## Configuration voltage & SPI flash settings
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
