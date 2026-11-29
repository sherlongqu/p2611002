# SoC bring-up build: RV32I SoC + MIG DDR3, compiled as flat sources.
#
# Same approach as build_ddr3_flat.tcl - the MIG IP generated in the GUI is
# pulled in as plain RTL (read_ip re-runs IP generation and fails for this
# instance).  The IDELAYCTRL reference-clock patch is applied automatically and
# verified, because a wrong reference clock builds fine but never calibrates.
#
# Unlike the DDR3-only bring-up this top has Ethernet and USB ports that have no
# carrier-board pins yet; constraints/soc_pins.xdc parks them on spare BANK14
# balls and gives the UART a real pin.

set part "xc7k325tffg676-2"
set top  "soc_top"

proc find_python {} {
    foreach cand {python python3 py} {
        set p [auto_execok $cand]
        if {$p eq ""} { continue }
        if {[catch {exec $p -c "print(1)"} out]} { continue }
        if {[string trim $out] eq "1"} { return $p }
    }
    return ""
}

set patcher [file normalize scripts/patch_mig_idelay_ref.py]
if {[file isfile $patcher]} {
    set py [find_python]
    if {$py ne ""} {
        if {[catch {exec $py $patcher 2>@1} out]} {
            error "IDELAY patch failed:\n$out"
        }
        puts "BUILD: idelay patch -> [string trim $out]"
    } else {
        puts "BUILD: WARNING no python - IDELAY patch not applied"
    }
}

set MIG_ROOT "mig_gen/mig_7series_0/user_design"
set MIG_RTL  "$MIG_ROOT/rtl"
set MIG_XDC  "$MIG_ROOT/constraints/mig_7series_0.xdc"
if {![file isdirectory $MIG_RTL]} {
    error "MIG sources not found in $MIG_RTL"
}

proc collect_verilog {dir} {
    set out {}
    foreach entry [glob -nocomplain -directory $dir *] {
        if {[file isdirectory $entry]} {
            set out [concat $out [collect_verilog $entry]]
        } elseif {[string match "*.v" $entry] && ![string match "*_sim.v" $entry]} {
            lappend out [file normalize $entry]
        }
    }
    return $out
}

# SoC sources: everything in rtl/ except the two standalone bring-up tops
set soc_srcs {}
foreach f [glob -nocomplain rtl/*.v] {
    set base [file tail $f]
    if {$base eq "ddr3_test_top.v" || $base eq "soc_top_ila.v"} { continue }
    lappend soc_srcs [file normalize $f]
}

set srcs [concat [collect_verilog $MIG_RTL] $soc_srcs]
puts "BUILD: [llength $srcs] verilog files (MIG + SoC)"

set fh [open [file normalize $MIG_RTL/mig_7series_0_mig.v] r]
set mig_txt [read $fh]
close $fh
if {[string first "clk_200_ref" $mig_txt] < 0} {
    error "MIG source has no clk_200_ref port - IDELAYCTRL reference patch missing"
}
puts "BUILD: IDELAYCTRL 200 MHz reference patch present"

file mkdir build
read_verilog $srcs
read_xdc [file normalize constraints/xc7k325t_core.xdc]
read_xdc [file normalize constraints/soc_pins.xdc]
read_xdc [file normalize constraints/ddr3_pins.xdc]
read_xdc [file normalize $MIG_XDC]

synth_design -top $top -part $part -verilog_define {USE_MIG_IP=1 SOC_MIN=1}
opt_design

# G22 sits far from the CMT column the placer picks for the MMCM in clk_gen;
# the IOB->MMCM rule has to be demoted, and only after synthesis (an XDC read
# before synth_design cannot resolve clk_50m_IBUF and silently drops it).
# clk_50m: G22 is far from the CMT column the placer picks for clk_gen's MMCM.
# eth_rxc: the parked RGMII receive clock sits on a non-CCIO ball (this build has
# no carrier board), so the IOB->BUFG dedicated-route rule cannot be met either.
# Both are demoted; neither is on the DDR3 datapath.
foreach netname {clk_50m_IBUF eth_rxc_IBUF} {
    set n [get_nets -quiet $netname]
    if {[llength $n]} {
        set_property CLOCK_DEDICATED_ROUTE FALSE $n
        puts "BUILD: waived clock rule on $netname"
    } else {
        puts "BUILD: WARNING net $netname not found"
    }
}

place_design
route_design

report_utilization    -file build/soc_utilization.rpt
report_timing_summary -file build/soc_timing_summary.rpt
write_bitstream -force build/soc_top.bit
puts "BUILD: bitstream = build/soc_top.bit"
puts "BUILD: DONE"
