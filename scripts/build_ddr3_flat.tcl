# DDR3 bring-up build (flat sources, no Vivado project).
#
# The MIG IP is generated once in the Vivado GUI for xc7k325tffg676-2
# (see docs/ddr3-bringup.md for the exact settings), and its generated RTL is
# then compiled as plain sources.  `read_ip` is deliberately NOT used: in batch
# mode it re-runs IP generation, which fails for this instance with a device
# mismatch and a file-delivery error.
#
# Layout expected by this script (copy both from the generated IP directory):
#
#   mig_gen/mig_7series_0/user_design/rtl/**/*.v
#   mig_gen/mig_7series_0/user_design/constraints/mig_7series_0.xdc
#
# Everything is resolved relative to the repository root, so the script is
# portable and carries no local absolute paths.

set part "xc7k325tffg676-2"
set top  "ddr3_test_top"

# ---------------------------------------------------------------------------
# The generated MIG RTL needs the IDELAYCTRL reference-clock fix (see
# docs/ddr3-bringup.md). Apply it here so a freshly generated IP can never be
# built without it - forgetting the patch produces a bitstream that loads fine
# but never completes DDR3 calibration.
# ---------------------------------------------------------------------------
proc find_python {} {
    # On Windows `auto_execok python3` can return the Microsoft Store alias stub,
    # which exists on PATH but cannot actually be executed. Probe each candidate.
    foreach cand {python python3 py} {
        set p [auto_execok $cand]
        if {$p eq ""} { continue }
        if {[catch {exec $p -c "print(1)"} out]} { continue }
        if {[string trim $out] eq "1"} { return $p }
    }
    return ""
}

proc run_idelay_patch {} {
    set patcher [file normalize scripts/patch_mig_idelay_ref.py]
    if {![file isfile $patcher]} {
        puts "BUILD: WARNING patch script not found - skipping"
        return
    }
    set py [find_python]
    if {$py eq ""} {
        puts "BUILD: WARNING no working python found - IDELAY patch NOT applied"
        return
    }
    if {[catch {exec $py $patcher 2>@1} out]} {
        error "IDELAY patch failed:\n$out"
    }
    puts "BUILD: idelay patch ([file tail $py]) -> [string trim $out]"
}
run_idelay_patch

set MIG_ROOT "mig_gen/mig_7series_0/user_design"
set MIG_RTL  "$MIG_ROOT/rtl"
set MIG_XDC  "$MIG_ROOT/constraints/mig_7series_0.xdc"

if {![file isdirectory $MIG_RTL]} {
    error "MIG sources not found in $MIG_RTL - generate the IP in the GUI first (docs/ddr3-bringup.md)"
}
if {![file isfile $MIG_XDC]} {
    error "MIG constraints not found: $MIG_XDC"
}

# recursive *.v collector, skipping the behavioural simulator models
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

set srcs [concat [collect_verilog $MIG_RTL] [list \
    [file normalize rtl/vendor/ddr3_rw.v] \
    [file normalize rtl/ddr3_test_top.v] \
]]
puts "BUILD: [llength $srcs] verilog files (MIG + bring-up top)"

# hard stop if the patch did not land - a wrong IDELAY reference clock still
# produces a valid bitstream, it just never calibrates
set fh [open [file normalize $MIG_RTL/mig_7series_0_mig.v] r]
set mig_txt [read $fh]
close $fh
if {[string first "clk_200_ref" $mig_txt] < 0} {
    error "MIG source has no clk_200_ref port - IDELAYCTRL reference patch missing"
}
puts "BUILD: IDELAYCTRL 200 MHz reference patch present"

file mkdir build
read_verilog $srcs
read_xdc [file normalize constraints/ddr3_test.xdc]
read_xdc [file normalize $MIG_XDC]

synth_design -top $top -part $part
opt_design

# The board has one 50 MHz oscillator, so a fabric MMCM raises it to the 500 MHz
# the regenerated MIG asks for.  G22 sits at IOB_X0Y124, far from the CMT column
# the placer picks, so the IOB->MMCM clock rule has to be demoted.  This can only
# be done AFTER synthesis: an XDC read before synth_design cannot resolve
# clk_50m_IBUF and silently drops the constraint.
# Note: do NOT tag the 500 MHz net BACKBONE - it runs through a BUFG and bitgen
# then fails DRC RTRES-1.  The MMCM->MMCM rule passes on its own.
set n_ibuf [get_nets -quiet clk_50m_IBUF]
if {[llength $n_ibuf]} {
    set_property CLOCK_DEDICATED_ROUTE FALSE $n_ibuf
    puts "BUILD: waived IOB->MMCM clock rule on clk_50m_IBUF"
} else {
    puts "BUILD: WARNING clk_50m_IBUF not found"
}

place_design
route_design

report_utilization    -file build/ddr3_utilization.rpt
report_timing_summary -file build/ddr3_timing_summary.rpt
write_bitstream -force build/ddr3_test.bit
puts "BUILD: bitstream = build/ddr3_test.bit"
puts "BUILD: DONE"
