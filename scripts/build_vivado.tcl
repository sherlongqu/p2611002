# Non-project Vivado batch build script for XC7K325T-2FFG676
set part "xc7k325tffg676-2"
set top  "soc_top"
set out_dir "build"

file mkdir $out_dir

read_verilog [glob rtl/*.v]
read_xdc constraints/xc7k325t_core.xdc

set synth_args [list -top $top -part $part]
if {[file exists "build/ip/mig_7series_0/mig_7series_0.xci"]} {
    read_ip build/ip/mig_7series_0/mig_7series_0.xci
    lappend synth_args -verilog_define USE_MIG_IP=1
}

eval synth_design $synth_args
opt_design
place_design
route_design

report_utilization -file $out_dir/utilization.rpt
report_timing_summary -file $out_dir/timing_summary.rpt

write_bitstream -force $out_dir/soc_top.bit
puts "Bitstream generated at $out_dir/soc_top.bit"
