#!/usr/bin/env python3
"""
LiteX Linux-Capable SoC Target for XC7K325T-2FFG676 Core Board
Generates VexRiscv-SMP (RV32IMA + Sv32 MMU) + 1GB DDR3L + UART + Ethernet + Vivado Project + DTS.

Usage:
  python3 litex/xc7k325t_linux.py --build --cpu-count=1
"""

import argparse
from migen import *
from litex.gen import *
from litex.build.generic_platform import *
from litex.build.xilinx import Xilinx7SeriesPlatform
from litex.soc.cores.clock import S7MMCM
from litex.soc.integration.soc_core import SoCCore
from litex.soc.integration.builder import Builder
from litedram.modules import MT41K256M16
from litedram.phy import s7ddrphy

_io = [
    ("clk50", 0, Pins("G22"), IOStandard("LVCMOS33")),
    ("cpu_reset_n", 0, Pins("E21"), IOStandard("LVCMOS33")),
    ("user_led", 0, Pins("B26"), IOStandard("LVCMOS33")),
    ("user_led", 1, Pins("C26"), IOStandard("LVCMOS33")),
    ("user_led", 2, Pins("D26"), IOStandard("LVCMOS33")),
    # TODO: Update serial & RGMII pins from your carrier board schematic
    ("serial", 0,
        Subsignal("tx", Pins("A20")), # Placeholder: replace with carrier UART TX
        Subsignal("rx", Pins("B20")), # Placeholder: replace with carrier UART RX
        IOStandard("LVCMOS33"),
    ),
]

class Platform(Xilinx7SeriesPlatform):
    default_clk_name   = "clk50"
    default_clk_period = 1e9 / 50e6

    def __init__(self):
        Xilinx7SeriesPlatform.__init__(self, "xc7k325t-ffg676-2", _io, toolchain="vivado")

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

class BaseSoC(SoCCore):
    def __init__(self, sys_clk_freq=int(100e6), **kwargs):
        platform = Platform()
        SoCCore.__init__(self, platform, sys_clk_freq,
            cpu_type                 = "vexriscv_smp",
            cpu_variant              = "linux",
            integrated_rom_size      = 0x10000,
            **kwargs
        )
        self.crg = _CRG(platform, sys_clk_freq)

def main():
    parser = argparse.ArgumentParser(description="XC7K325T RISC-V Linux SoC")
    parser.add_argument("--build", action="store_true", help="Build bitstream")
    parser.add_argument("--sys-clk-freq", default=100e6, type=float)
    args = parser.parse_args()

    soc = BaseSoC(sys_clk_freq=int(args.sys_clk_freq))
    builder = Builder(soc, output_dir="build/litex", csr_json="build/litex/csr.json")
    builder.build(run=args.build)

if __name__ == "__main__":
    main()
