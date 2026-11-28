set_property PACKAGE_PIN G22 [get_ports clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports clk_50m]
create_clock -period 20.000 -name clk_50m [get_ports clk_50m]
set_property PACKAGE_PIN E21 [get_ports rst_n]
set_property IOSTANDARD LVCMOS33 [get_ports rst_n]
set_property PACKAGE_PIN B26 [get_ports {led[2]}]
set_property PACKAGE_PIN C26 [get_ports {led[1]}]
set_property PACKAGE_PIN D26 [get_ports {led[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

# NOTE: the clock-route waivers for the 50 MHz -> MMCM -> MMCM cascade cannot
# live here: net names like clk_50m_IBUF only exist after synthesis, and an XDC
# read before synth_design warns "no nets matched" and drops them. They are
# applied in scripts/build_ddr3_flat.tcl right after opt_design instead.
