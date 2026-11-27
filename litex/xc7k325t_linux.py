#!/usr/bin/env python3
"""
LiteX Linux-Capable SoC Target for XC7K325T-2FFG676 Core Board
Generates VexRiscv-SMP (RV32IMA + Sv32 MMU) + 1GB DDR3L (2x MT41K256M16TW-107:P)
+ LiteUART + Vivado Project + Linux Device Tree (rv32.dts).

Usage:
  1. Fill in the Bank 32/33 DDR3L pins in `_io["ddram"]` and carrier UART pins in `_io["serial"]`.
  2. Run: python3 litex/xc7k325t_linux.py --with-ddr3 --build
"""

import os
import argparse
from migen import *
from litex.gen import *
from litex.build.generic_platform import *
from litex.build.xilinx import Xilinx7SeriesPlatform
from litex.soc.cores.clock import S7MMCM
from litex.soc.cores.led import LedChaser
from litex.soc.integration.soc_core import SoCCore
from litex.soc.integration.builder import Builder
from litedram.modules import MT41K256M16
from litedram.phy import s7ddrphy

_io = [
    ("clk50", 0, Pins("G22"), IOStandard("LVCMOS33")),
    ("cpu_reset_n", 0, Pins("E21"), IOStandard("LVCMOS33")),
    ("user_led", 0, Pins("B26 C26 D26"), IOStandard("LVCMOS33")),

    # TODO: Replace with your carrier board UART pins (via FPC1/FPC2)
    ("serial", 0,
        Subsignal("tx", Pins("A20")),
        Subsignal("rx", Pins("B20")),
        IOStandard("LVCMOS33"),
    ),

    # TODO: Populate Bank 32 (DQ/DQS/DM) & Bank 33 (A/BA/Ctrl) DDR3L pins from core board schematic
    ("ddram", 0,
        Subsignal("a", Pins(
            "TODO_A0 TODO_A1 TODO_A2 TODO_A3 TODO_A4 TODO_A5 TODO_A6 TODO_A7 "
            "TODO_A8 TODO_A9 TODO_A10 TODO_A11 TODO_A12 TODO_A13 TODO_A14"),
            IOStandard("SSTL15")),
        Subsignal("ba",      Pins("TODO_BA0 TODO_BA1 TODO_BA2"), IOStandard("SSTL15")),
        Subsignal("ras_n",   Pins("TODO_RAS_N"), IOStandard("SSTL15")),
        Subsignal("cas_n",   Pins("TODO_CAS_N"), IOStandard("SSTL15")),
        Subsignal("we_n",    Pins("TODO_WE_N"),  IOStandard("SSTL15")),
        Subsignal("cs_n",    Pins("TODO_CS_N"),  IOStandard("SSTL15")),
        Subsignal("dm",      Pins("TODO_DM0 TODO_DM1 TODO_DM2 TODO_DM3"), IOStandard("SSTL15")),
        Subsignal("dq",      Pins(
            "TODO_DQ0  TODO_DQ1  TODO_DQ2  TODO_DQ3  TODO_DQ4  TODO_DQ5  TODO_DQ6  TODO_DQ7  "
            "TODO_DQ8  TODO_DQ9  TODO_DQ10 TODO_DQ11 TODO_DQ12 TODO_DQ13 TODO_DQ14 TODO_DQ15 "
            "TODO_DQ16 TODO_DQ17 TODO_DQ18 TODO_DQ19 TODO_DQ20 TODO_DQ21 TODO_DQ22 TODO_DQ23 "
            "TODO_DQ24 TODO_DQ25 TODO_DQ26 TODO_DQ27 TODO_DQ28 TODO_DQ29 TODO_DQ30 TODO_DQ31"),
            IOStandard("SSTL15_T_DCI"), Misc("IN_TERM=UNTUNED_SPLIT_40")),
        Subsignal("dqs_p",   Pins("TODO_DQS0_P TODO_DQS1_P TODO_DQS2_P TODO_DQS3_P"),
            IOStandard("DIFF_SSTL15_T_DCI"), Misc("IN_TERM=UNTUNED_SPLIT_40")),
        Subsignal("dqs_n",   Pins("TODO_DQS0_N TODO_DQS1_N TODO_DQS2_N TODO_DQS3_N"),
            IOStandard("DIFF_SSTL15_T_DCI"), Misc("IN_TERM=UNTUNED_SPLIT_40")),
        Subsignal("clk_p",   Pins("TODO_CK_P"),   IOStandard("DIFF_SSTL15")),
        Subsignal("clk_n",   Pins("TODO_CK_N"),   IOStandard("DIFF_SSTL15")),
        Subsignal("cke",     Pins("TODO_CKE"),    IOStandard("SSTL15")),
        Subsignal("odt",     Pins("TODO_ODT"),    IOStandard("SSTL15")),
        Subsignal("reset_n", Pins("TODO_RST_N"),  IOStandard("SSTL15")),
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
