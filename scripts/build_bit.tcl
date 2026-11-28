# Plain bitstream build (no debug core - BASIC license excludes ILA).
set part "xc7k325tffg676-2"
set top  "soc_top"
file mkdir build

read_verilog [glob rtl/*.v]
read_xdc constraints/xc7k325t_core.xdc
synth_design -top $top -part $part
opt_design
place_design
route_design
report_utilization    -file build/utilization.rpt
report_timing_summary -file build/timing_summary.rpt
write_bitstream -force build/soc_top.bit
puts "BUILD: bitstream = build/soc_top.bit"
puts "BUILD: DONE"
