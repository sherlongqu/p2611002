# Flat build: GUI-generated MIG RTL + vendor DDR3 test + board pins.
# MIG simulator models (*_sim.v) are excluded on purpose: they redefine
# modules that the synthesis sources already provide.
set part "xc7k325tffg676-2"
set top  "ddr3_test_top"
file mkdir build

set mig_srcs [list \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/mig_7series_0.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/mig_7series_0_mig.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/clocking/mig_7series_v4_2_clk_ibuf.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/clocking/mig_7series_v4_2_infrastructure.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/clocking/mig_7series_v4_2_iodelay_ctrl.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/clocking/mig_7series_v4_2_tempmon.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_arb_mux.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_arb_row_col.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_arb_select.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_bank_cntrl.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_bank_common.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_bank_compare.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_bank_mach.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_bank_queue.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_bank_state.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_col_mach.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_mc.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_rank_cntrl.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_rank_common.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_rank_mach.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/controller/mig_7series_v4_2_round_robin_arb.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ecc/mig_7series_v4_2_ecc_buf.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ecc/mig_7series_v4_2_ecc_dec_fix.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ecc/mig_7series_v4_2_ecc_gen.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ecc/mig_7series_v4_2_ecc_merge_enc.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ecc/mig_7series_v4_2_fi_xor.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ip_top/mig_7series_v4_2_mem_intfc.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ip_top/mig_7series_v4_2_memc_ui_top_std.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_byte_group_io.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_byte_lane.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_calib_top.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_if_post_fifo.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_mc_phy.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_mc_phy_wrapper.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_of_pre_fifo.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_4lanes.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_ck_addr_cmd_delay.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_dqs_found_cal.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_dqs_found_cal_hr.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_init.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_ocd_cntlr.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_ocd_data.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_ocd_edge.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_ocd_lim.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_ocd_mux.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_ocd_po_cntlr.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_ocd_samp.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_oclkdelay_cal.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_prbs_rdlvl.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_rdlvl.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_tempmon.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_top.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_wrcal.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_wrlvl.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_phy_wrlvl_off_delay.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_prbs_gen.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_ddr_skip_calib_tap.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_poc_cc.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_poc_edge_store.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_poc_meta.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_poc_pd.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_poc_tap_base.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/phy/mig_7series_v4_2_poc_top.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ui/mig_7series_v4_2_ui_cmd.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ui/mig_7series_v4_2_ui_rd_data.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ui/mig_7series_v4_2_ui_top.v \
    C:/Users/slg/Documents/deepseek-harness/default-workspace/p2611002-work/mig_gen/mig_7series_0/user_design/rtl/ui/mig_7series_v4_2_ui_wr_data.v \
    [file normalize rtl/vendor/ddr3_rw.v] \
    [file normalize rtl/ddr3_test_top.v] ]
read_verilog $mig_srcs
puts "BUILD: read [llength $mig_srcs] verilog files"
read_xdc [file normalize constraints/ddr3_test.xdc]
read_xdc [file normalize mig_gen/mig_7series_0/user_design/constraints/mig_7series_0.xdc]

synth_design -top $top -part $part
opt_design

# Clock-route waivers, applied AFTER the nets exist (an XDC read before
# synth_design cannot resolve clk_50m_IBUF and silently drops the constraint).
# G22 sits at IOB_X0Y124, far from the CMT column the placer picks for the
# 50 MHz -> 500 MHz MMCM pair, so both clock rules need demoting:
#   rule_gclkio_mmcm_*  : IOB -> MMCM not in the same clock region  -> FALSE
#   rule_mmcm_mmcm      : MMCM -> MMCM cascade                      -> BACKBONE
set n_ibuf [get_nets -quiet clk_50m_IBUF]
if {[llength $n_ibuf]} {
    set_property CLOCK_DEDICATED_ROUTE FALSE $n_ibuf
    puts "BUILD: waived IOB->MMCM clock rule on clk_50m_IBUF"
} else {
    puts "BUILD: WARNING clk_50m_IBUF not found"
}
# Do NOT tag the 500 MHz net BACKBONE: it runs through a BUFG, and bitgen then
# fails DRC RTRES-1 ("BACKBONE set but no backbone resources used"). The
# MMCM -> MMCM rule already passes on its own.

place_design
route_design
report_utilization    -file build/ddr3_utilization.rpt
report_timing_summary -file build/ddr3_timing_summary.rpt
write_bitstream -force build/ddr3_test.bit
puts "BUILD: bitstream = build/ddr3_test.bit"
puts "BUILD: DONE"
