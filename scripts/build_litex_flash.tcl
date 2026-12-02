# Vivado batch build for the XC7K325T LiteX SoC (with QSPI flash support).
#
# Usage: copy this file plus these four sources into the Vivado working dir,
# then run   vivado -mode batch -source build_litex_flash.tcl
#
#   xc7k325t_linux.v                     (LiteX generated)
#   xc7k325t_linux.xdc                   (LiteX generated)
#   xc7k325t_linux_rom.init              (LiteX generated - REQUIRED: the .v
#                                         reads it with $readmemh; without it the
#                                         BIOS ROM synthesises to zeros and the
#                                         SoC boots completely silent)
#   xc7k325t_linux_sram.init             (LiteX generated, may be empty)
#   Ram_1w_1rs_Generic.v                 (pythondata_cpu_vexriscv_smp)
#   VexRiscvLitexSmpCluster_*_Ood_Wm.v   (pythondata_cpu_vexriscv_smp)
#
# G22 is not in the CMT column of the MMCM used here, so the clock route has to
# be relaxed; net names such as clk50_IBUF only exist after synthesis, hence the
# set_property below and not an entry in the XDC.

create_project -force -name xc7k325t_linux -part xc7k325t-ffg676-2
set_msg_config -id {Common 17-55} -new_severity {Warning}

read_verilog {Ram_1w_1rs_Generic.v}
read_verilog {VexRiscvLitexSmpCluster_Cc1_Iw32Is4096Iy1_Dw32Ds4096Dy1_ITs4DTs4_Ood_Wm.v}
read_verilog {xc7k325t_linux.v}

read_xdc xc7k325t_linux.xdc
set_property PROCESSING_ORDER EARLY [get_files xc7k325t_linux.xdc]

synth_design -directive default -top xc7k325t_linux -part xc7k325t-ffg676-2
report_utilization -file xc7k325t_linux_utilization_synth.rpt

set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets clk50_IBUF]

opt_design -directive default
place_design -directive default
report_io -file xc7k325t_linux_io.rpt
write_checkpoint -force xc7k325t_linux_place.dcp

route_design -directive default
phys_opt_design -directive default
report_timing_summary -datasheet -max_paths 10 -file xc7k325t_linux_timing.rpt
report_drc -file xc7k325t_linux_drc.rpt

set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

write_bitstream -force xc7k325t_linux.bit
quit
