#!/usr/bin/env python3
"""
LiteX Linux-Capable SoC Target for XC7K325T-2FFG676 Core Board
Generates VexRiscv-SMP (RV32IMA + Sv32 MMU) + 1GB DDR3L (2x MT41K256M16TW-107:P)
+ JTAG UART (console over the CH347 chain, no pins needed) + Vivado sources
+ Linux Device Tree (rv32.dts).

Console: uart_name="jtag_uart" instantiates LiteX's JTAGPHY on BSCANE2 USER1.
The wire format is data_width + 3 bits LSB first, so a small host tool can drive
it over the same XVC bridge used for programming (see scripts/litex_jtag_console.py).

Usage:
  python3 litex/xc7k325t_linux.py --with-ddr3           # generate sources only
  python3 litex/xc7k325t_linux.py --with-ddr3 --build   # also run Vivado (needs it installed)
"""

import os
import argparse
from migen import *
from litex.gen import *
from litex.build.generic_platform import *
from litex.build.xilinx import Xilinx7SeriesPlatform
from litex.soc.cores.clock import S7MMCM, S7IDELAYCTRL
from litex.soc.cores.led import LedChaser
from litex.soc.integration.soc_core import SoCCore
from litex.soc.integration.builder import Builder
from litedram.modules import MT41K256M16

# Route main RAM through the Wishbone/L2 path: VexRiscv-SMP's native LiteDRAM
# interface needs byte write enables that this PHY does not expose the way it
# expects (LiteX raises exactly that error), and the pre-generated netlist set
# only ships Ldw16/32/64/128, not the 256-bit port our 32-bit DDR3 would use.
# Wishbone uses the ``..._Ood_Wm`` netlist, which is present.
from litex.soc.cores.cpu import vexriscv_smp as _vxsmp
_vxsmp.VexRiscvSMP.wishbone_memory = True
from litedram.phy import s7ddrphy

_io = [
    ("clk50", 0, Pins("G22"), IOStandard("LVCMOS33")),
    ("cpu_reset_n", 0, Pins("E21"), IOStandard("LVCMOS33")),
    ("user_led", 0, Pins("B26 C26 D26"), IOStandard("LVCMOS33")),

    # No UART pins: the console runs over JTAG (uart_name="jtag_uart").

    # Complete DDR3L pins (Bank 32 DQ/DQS/DM + Bank 33 ADDR/BA/CTRL) verified from schematic
    ("ddram", 0,
        Subsignal("a", Pins(
            "AC9 AA7 AC8 AD9 W8 AF8 V8 AD8 "
            "V7  AA8 W9  Y7  W10 AB7 Y8"),
            IOStandard("SSTL15")),
        Subsignal("ba",      Pins("AF9 V9 AA10"), IOStandard("SSTL15")),
        Subsignal("ras_n",   Pins("Y11"),  IOStandard("SSTL15")),
        Subsignal("cas_n",   Pins("AB11"), IOStandard("SSTL15")),
        Subsignal("we_n",    Pins("AF10"), IOStandard("SSTL15")),
        Subsignal("cs_n",    Pins("AB10"), IOStandard("SSTL15")),
        Subsignal("dm",      Pins("AF15 AA15 AB19 V14"), IOStandard("SSTL15")),
        Subsignal("dq",      Pins(
            "AF14 AF17 AE15 AE17 AD16 AF20 AD15 AF19 "
            "AB15 AC14 AA18 AA14 AB16 AB14 AA17 AD14 "
            "AC19 AD19 AD18 AA19 AC17 AA20 AC18 AB17 "
            "Y17  V16  V17  W14  W15  W16  V19  V18"),
            IOStandard("SSTL15_T_DCI"), Misc("IN_TERM=UNTUNED_SPLIT_40")),
        Subsignal("dqs_p",   Pins("AE18 Y15 AD20 W18"),
            IOStandard("DIFF_SSTL15_T_DCI"), Misc("IN_TERM=UNTUNED_SPLIT_40")),
        Subsignal("dqs_n",   Pins("AF18 Y16 AE20 W19"),
            IOStandard("DIFF_SSTL15_T_DCI"), Misc("IN_TERM=UNTUNED_SPLIT_40")),
        Subsignal("clk_p",   Pins("AA9"), IOStandard("DIFF_SSTL15")),
        Subsignal("clk_n",   Pins("AB9"), IOStandard("DIFF_SSTL15")),
        Subsignal("cke",     Pins("Y10"),  IOStandard("SSTL15")),
        Subsignal("odt",     Pins("AC11"), IOStandard("SSTL15")),
        Subsignal("reset_n", Pins("AF7"),  IOStandard("SSTL15")),
        Misc("SLEW=FAST"),
    ),
]


class Platform(Xilinx7SeriesPlatform):
    default_clk_name   = "clk50"
    default_clk_period = 1e9 / 50e6

    def __init__(self):
        Xilinx7SeriesPlatform.__init__(self, "xc7k325t-ffg676-2", _io, toolchain="vivado")
        self.toolchain.bitstream_commands.extend([
            "set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]",
            "set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]",
            "set_property CFGBVS VCCO [current_design]",
            "set_property CONFIG_VOLTAGE 3.3 [current_design]",
        ])


class _CRG(LiteXModule):
    def __init__(self, platform, sys_clk_freq):
        self.cd_sys    = ClockDomain()
        self.cd_sys4x  = ClockDomain()
        self.cd_idelay = ClockDomain()

        clk50 = platform.request("clk50")
        rst_n = platform.request("cpu_reset_n")

        self.pll = pll = S7MMCM(speedgrade=-2)
        self.comb += pll.reset.eq(~rst_n)
        pll.register_clkin(clk50, 50e6)
        pll.create_clkout(self.cd_sys, sys_clk_freq)
        pll.create_clkout(self.cd_sys4x, 4 * sys_clk_freq)
        pll.create_clkout(self.cd_idelay, 200e6)
        self.idelayctrl = S7IDELAYCTRL(self.cd_idelay)


class BaseSoC(SoCCore):
    def __init__(self, sys_clk_freq=int(100e6), with_ddr3=False, **kwargs):
        platform = Platform()
        SoCCore.__init__(self, platform, sys_clk_freq,
            cpu_type            = "vexriscv_smp",
            cpu_variant         = "linux",
            uart_name           = "jtag_uart",
            integrated_rom_size = 0x10000,
            **kwargs
        )
        self.crg = _CRG(platform, sys_clk_freq)

        if with_ddr3:
            self.ddrphy = s7ddrphy.K7DDRPHY(
                platform.request("ddram"),
                memtype      = "DDR3",
                nphases      = 4,
                sys_clk_freq = sys_clk_freq,
            )
            self.add_sdram("sdram",
                phy           = self.ddrphy,
                module        = MT41K256M16(sys_clk_freq, "1:4"),
                l2_cache_size = kwargs.get("l2_cache_size", 8192),
            )

        self.leds = LedChaser(
            pads         = platform.request_all("user_led"),
            sys_clk_freq = sys_clk_freq,
        )


def main():
    parser = argparse.ArgumentParser(description="XC7K325T RISC-V Linux SoC")
    parser.add_argument("--build", action="store_true", help="Build Vivado bitstream")
    parser.add_argument("--with-ddr3", action="store_true", help="Enable 1GB DDR3L (requires Bank 32/33 pins)")
    parser.add_argument("--sys-clk-freq", default=100e6, type=float)
    args = parser.parse_args()

    soc = BaseSoC(sys_clk_freq=int(args.sys_clk_freq), with_ddr3=args.with_ddr3)
    builder = Builder(soc, output_dir="build/litex", csr_json="build/litex/csr.json")
    builder.build(run=args.build)

    # Generate Linux Device Tree directly from LiteX csr.json
    os.system("python3 -m litex.tools.litex_json2dts_linux build/litex/csr.json > build/litex/rv32.dts 2>/dev/null || true")


if __name__ == "__main__":
    main()
