# Vendor DDR3 read/write test on the real MIG IP + real board pins.
# All ports are constrained (clk/rst/leds); DDR3 pins come from the MIG IP's
# own generated constraints, so this build has no unconstrained I/O.
set part "xc7k325tffg676-2"
set top  "ddr3_test_top"
file mkdir build

read_verilog [list \
    rtl/clk_gen.v \
    rtl/vendor/ddr3_rw.v \
    rtl/ddr3_test_top.v ]
read_xdc constraints/ddr3_test.xdc

read_ip [file normalize build/ip/mig_7series_0/mig_7series_0.xci]
puts "MIG: [get_ips mig_7series_0] version [get_property IPDEF [get_ips mig_7series_0]]"
upgrade_ip [get_ips mig_7series_0]
generate_target all [get_ips mig_7series_0]

synth_design -top $top -part $part
opt_design
place_design
route_design
report_utilization    -file build/ddr3_utilization.rpt
report_timing_summary -file build/ddr3_timing_summary.rpt
write_bitstream -force build/ddr3_test.bit
puts "BUILD: bitstream = build/ddr3_test.bit"
puts "BUILD: DONE"
