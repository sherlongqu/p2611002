# Program the SoC bitstream through the XVC cable.
open_hw_manager
connect_hw_server -url localhost:3121
open_hw_target -xvc_url 127.0.0.1:2542
set dev [lindex [get_hw_devices] 0]
current_hw_device $dev
puts "PROBE: device = $dev"

set bit [file normalize build/soc_top.bit]
puts "PROBE: bitstream = $bit"
set_property PROGRAM.FILE $bit $dev
program_hw_devices $dev
puts "PROBE: program_hw_devices returned"

refresh_hw_device -update_hw_probes false $dev
foreach p {DONE IDCODE PART} {
    if {![catch {set v [get_property $p $dev]}]} { puts "PROBE: $p = $v" }
}
puts "PROBE: DONE"
