# SoC peripheral pins (UART / RGMII / USB) on BANK14, VCCO = 3.3 V.
#
# Ball names are taken from Vivado's own package data for xc7k325tffg676
# (get_package_pins, BANK == 14) - guessing them from a low-resolution schematic
# produced names that do not exist in this package.
#
# This core board has no carrier card, so these land on the 120-pin connectors and
# are otherwise unused.  UART is the one that matters for bring-up: wire the
# CH347 UART to L22 (uart_tx) and L23 (uart_rx) to get a console on
# /dev/ttyACM0 at 115200 8N1.  Ethernet and USB stay parked until a carrier board
# defines the real pinout.

## UART console (CH347 UART, 115200 8N1)
set_property PACKAGE_PIN L22 [get_ports uart_tx]
set_property IOSTANDARD LVCMOS33 [get_ports uart_tx]
set_property PACKAGE_PIN L23 [get_ports uart_rx]
set_property IOSTANDARD LVCMOS33 [get_ports uart_rx]

## Gigabit Ethernet RGMII (parked on spare BANK14 balls)
set_property PACKAGE_PIN J21 [get_ports {eth_txc}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_txc}]
set_property PACKAGE_PIN J23 [get_ports {eth_tx_ctl}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_tx_ctl}]
set_property PACKAGE_PIN J24 [get_ports {eth_txd[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_txd[0]}]
set_property PACKAGE_PIN J25 [get_ports {eth_txd[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_txd[1]}]
set_property PACKAGE_PIN J26 [get_ports {eth_txd[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_txd[2]}]
set_property PACKAGE_PIN K21 [get_ports {eth_txd[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_txd[3]}]
set_property PACKAGE_PIN K22 [get_ports {eth_rxc}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_rxc}]
set_property PACKAGE_PIN K23 [get_ports {eth_rx_ctl}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_rx_ctl}]
set_property PACKAGE_PIN L21 [get_ports {eth_rxd[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_rxd[0]}]
set_property PACKAGE_PIN H21 [get_ports {eth_rxd[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_rxd[1]}]
set_property PACKAGE_PIN H22 [get_ports {eth_rxd[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_rxd[2]}]
set_property PACKAGE_PIN H23 [get_ports {eth_rxd[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_rxd[3]}]
set_property PACKAGE_PIN H24 [get_ports {eth_rst_n}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_rst_n}]
set_property PACKAGE_PIN H26 [get_ports {eth_mdc}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_mdc}]
set_property PACKAGE_PIN G21 [get_ports {eth_mdio}]
set_property IOSTANDARD LVCMOS33 [get_ports {eth_mdio}]

## USB 1.1 FS soft-PHY (parked)
set_property PACKAGE_PIN G23 [get_ports usb_dp]
set_property IOSTANDARD LVCMOS33 [get_ports usb_dp]
set_property PACKAGE_PIN G24 [get_ports usb_dm]
set_property IOSTANDARD LVCMOS33 [get_ports usb_dm]
set_property PACKAGE_PIN G25 [get_ports usb_pullup]
set_property IOSTANDARD LVCMOS33 [get_ports usb_pullup]
