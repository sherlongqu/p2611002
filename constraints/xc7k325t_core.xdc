## Xilinx Kintex-7 XC7K325T-2FFG676 Constraints
## Core board pins verified from schematic (Bank 14, VCCO = 3.3V)

## 50 MHz onboard active crystal oscillator (X1 -> Pin G22)
set_property PACKAGE_PIN G22 [get_ports clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports clk_50m]
create_clock -period 20.000 -name clk_50m [get_ports clk_50m]

## Onboard Reset Button SW1 (IO9_B14_P -> Pin E21, active low, 10k pull-up)
set_property PACKAGE_PIN E21 [get_ports rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports rst_n]

## Onboard User LEDs (Bank 14: LED1=B26, LED2=C26, LED3=D26)
set_property PACKAGE_PIN B26 [get_ports {led[0]}]
set_property PACKAGE_PIN C26 [get_ports {led[1]}]
set_property PACKAGE_PIN D26 [get_ports {led[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]

## Carrier Board Pins (via 120-Pin FPC1 / FPC2 connectors)
## TODO: Fill in your carrier board schematic pins for UART, Ethernet RGMII, and USB

## UART (CH347 /dev/ttyACM0)
# set_property PACKAGE_PIN <PIN> [get_ports uart_tx]
# set_property IOSTANDARD LVCMOS33 [get_ports uart_tx]
# set_property PACKAGE_PIN <PIN> [get_ports uart_rx]
# set_property IOSTANDARD LVCMOS33 [get_ports uart_rx]

## Gigabit Ethernet RGMII PHY
# create_clock -period 8.000 -name eth_rxc [get_ports eth_rxc]
# set_property PACKAGE_PIN <PIN> [get_ports eth_rxc]
# set_property PACKAGE_PIN <PIN> [get_ports eth_rx_ctl]
# set_property PACKAGE_PIN <PIN> [get_ports {eth_rxd[0]}]
# set_property PACKAGE_PIN <PIN> [get_ports {eth_rxd[1]}]
# set_property PACKAGE_PIN <PIN> [get_ports {eth_rxd[2]}]
# set_property PACKAGE_PIN <PIN> [get_ports {eth_rxd[3]}]
# set_property PACKAGE_PIN <PIN> [get_ports eth_txc]
# set_property PACKAGE_PIN <PIN> [get_ports eth_tx_ctl]
# set_property PACKAGE_PIN <PIN> [get_ports {eth_txd[0]}]
# set_property PACKAGE_PIN <PIN> [get_ports {eth_txd[1]}]
# set_property PACKAGE_PIN <PIN> [get_ports {eth_txd[2]}]
# set_property PACKAGE_PIN <PIN> [get_ports {eth_txd[3]}]
# set_property PACKAGE_PIN <PIN> [get_ports eth_rst_n]
# set_property PACKAGE_PIN <PIN> [get_ports eth_mdc]
# set_property PACKAGE_PIN <PIN> [get_ports eth_mdio]
# set_property IOSTANDARD LVCMOS33 [get_ports {eth_*}]

## USB Full-Speed (12 Mbps) Soft-PHY
# set_property PACKAGE_PIN <PIN> [get_ports usb_dp]
# set_property PACKAGE_PIN <PIN> [get_ports usb_dm]
# set_property PACKAGE_PIN <PIN> [get_ports usb_pullup]
# set_property IOSTANDARD LVCMOS33 [get_ports {usb_*}]

## NOTE: DDR3L (2x MT41K256M16TW-107:P) resides in Bank 32 (DQ/DQS/DM) and
## Bank 33 (ADDR/BA/CTRL) at 1.5V (SSTL15), managed by mig_7series_0.xci.

## Configuration voltage & SPI flash settings (MT25QL128 on Bank 14)
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
