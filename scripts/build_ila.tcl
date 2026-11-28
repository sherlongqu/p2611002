# NOTE: requires a Vivado licence that includes debug cores (create_debug_core).
#       The free BASIC licence rejects it, which is why the bring-up design
#       uses the BSCANE2 status register instead.
# Non-project build with an ILA inserted after synthesis (create_debug_core).
# Probe0 (12 bit, LSB first) = {uart_tx, led[0], led[1], led[2], dbg_cnt[7:0]}
#   -> bit 11 = uart_tx, so a trigger on "bit11 == 0" catches a UART start bit.
set part "xc7k325tffg676-2"
set top  "soc_top_ila"
file mkdir build

read_verilog [glob rtl/*.v]
read_xdc constraints/xc7k325t_core.xdc
synth_design -top $top -part $part -flatten_hierarchy none
puts "BUILD: synthesis done"

# --- insert ILA ---
create_debug_core u_ila_0 ila
set_property port_width 12 [get_debug_ports u_ila_0/probe0]
set_property C_DATA_DEPTH 8192 [get_debug_cores u_ila_0]
set_property C_INPUT_PIPE_STAGES 1 [get_debug_cores u_ila_0]
connect_debug_port u_ila_0/clk [get_nets clk_50m]
connect_debug_port u_ila_0/probe0 [get_nets {uart_tx led[0] led[1] led[2] dbg_cnt[0] dbg_cnt[1] dbg_cnt[2] dbg_cnt[3] dbg_cnt[4] dbg_cnt[5] dbg_cnt[6] dbg_cnt[7]}]
implement_debug_core
puts "BUILD: ILA inserted (12 bit, depth 8192)"

# --- implementation ---
opt_design
place_design
route_design
report_utilization    -file build/utilization.rpt
report_timing_summary -file build/timing_summary.rpt
write_bitstream     -force build/soc_top_ila.bit
write_debug_probes  -force build/soc_top_ila.ltx
puts "BUILD: bitstream build/soc_top_ila.bit"
puts "BUILD: probes    build/soc_top_ila.ltx"
puts "BUILD: DONE"
