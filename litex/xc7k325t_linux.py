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
from litex.soc.cores.jtag import XilinxJTAG
from migen.genlib.cdc import AsyncResetSynchronizer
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
            IOStandard("SSTL15_T_DCI")),
        Subsignal("dqs_p",   Pins("AE18 Y15 AD20 W18"),
            IOStandard("DIFF_SSTL15_T_DCI")),
        Subsignal("dqs_n",   Pins("AF18 Y16 AE20 W19"),
            IOStandard("DIFF_SSTL15_T_DCI")),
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


class JtagDiag(LiteXModule):
    """Diagnostic register on a private JTAG chain (USER2 by default).

    The LiteX JTAG UART needs a multi-phase host protocol, so this exposes a plain
    32-bit shift register that a simple XVC client can read:

        sel 0 : sys-domain cycle counter (advances => clock domain alive)
        sel 1 : UART CSR write strobes (advances => CPU writes the console)
        sel 2 : {tag 0x5, cpu_rst, sys_rst, tx_fifo.ready, tx_fifo.valid, pll.locked}
        sel 3 : peripheral-bus transaction count (advances => the CPU executes)

    Selector = low 2 bits of the shifted-in word, latched on Update-DR; the value
    is returned by the next DR access. Deliberately slice-free: migen's slice
    lowering rejects the usual Cat(sr[1:], tdi) idiom here.
    """
    def __init__(self, platform, pll_locked, uart, cpu_pbus=None,
                 sys_rst=None, cpu_rst=None, chain=2):
        jtag = XilinxJTAG(primitive="BSCANE2", chain=chain, platform=platform)
        self.jtag = jtag

        cycles   = Signal(32)
        tx_bytes = Signal(32)
        pbus_cnt = Signal(32)
        status   = Signal(32)
        mux      = Signal(32)
        sr       = Signal(32)
        sel      = Signal(2)

        self.sync += cycles.eq(cycles + 1)
        # With a PHY attached, uart.sink is the RX path; the CPU's console
        # writes show up as uart._rxtx.wr_stb (CSR write into the TX FIFO).
        self.sync += If(uart._rxtx.wr_stb, tx_bytes.eq(tx_bytes + 1))
        if cpu_pbus is not None:
            self.sync += If(cpu_pbus.cyc & cpu_pbus.stb, pbus_cnt.eq(pbus_cnt + 1))
        self.comb += status.eq((0x5 << 8)
                               | (uart.tx_fifo.source.ready << 2)
                               | (uart.tx_fifo.source.valid << 1)
                               | pll_locked)
        self.comb += [
            status[3].eq(sys_rst if sys_rst is not None else 0),
            status[4].eq(cpu_rst if cpu_rst is not None else 0),
        ]

        # "sel" selects which value the next capture returns.
        self.sync.jtag += [
            If(sel == 0,
                mux.eq(cycles)
            ).Elif(sel == 1,
                mux.eq(tx_bytes)
            ).Else(
                mux.eq(status)
            )
        ]
        self.sync.jtag += [
            If(sel == 3, mux.eq(pbus_cnt))
        ]
        self.sync.jtag += [
            If(jtag.capture,
                sr.eq(mux)
            ).Elif(jtag.shift,
                sr.eq((sr >> 1) | (jtag.tdi << 31))
            )
        ]
        self.sync.jtag += If(jtag.update, sel.eq(sr & 0x3))
        self.comb += jtag.tdo.eq(sr & 1)


class JtagConsole(LiteXModule):
    """Console over JTAG with proper flow control.

    Taps the UART transmit *stream* (uart.source) rather than the CSR write
    strobe: without backpressure the 16-byte UART TX FIFO fills (its normal
    consumer, LiteX's JTAGPHY, never drains) and the firmware blocks inside
    uart_putc's txfull poll after a dozen characters.

        status word: [31:24] magic 0xC, [9] rx_busy, [8] byte_ready, [7:0] byte
        host writes bit0=1 on Update-DR to consume the byte, then 0 to re-arm
        the edge detector.
    """
    def __init__(self, platform, uart, chain=2):
        jtag = XilinxJTAG(primitive="BSCANE2", chain=chain, platform=platform)
        self.jtag = jtag

        data  = Signal(8)
        valid = Signal()
        cons_toggle = Signal()          # jtag domain
        s1 = Signal(); s2 = Signal(); s3 = Signal()

        # Accept a byte into the one-entry slot; release the next one once the
        # host has consumed what is there.
        # Host -> CPU: latch the byte in the JTAG domain, hand it over with a
        # toggle, and hold it on uart.sink until the UART accepts it.
        rx_data_j = Signal(8)
        rx_push_t = Signal()            # jtag domain
        r1 = Signal(); r2 = Signal(); r3 = Signal()
        rx_data  = Signal(8)
        rx_valid = Signal()

        self.comb += uart.source.ready.eq(~valid)
        self.sync += [
            s1.eq(cons_toggle),
            s2.eq(s1),
            s3.eq(s2),
            If(uart.source.valid & ~valid,
                data.eq(uart.source.data),
                valid.eq(1)
            ).Elif(s2 & ~s3,        # rising edge only: the host's "re-arm" write
                valid.eq(0)         # must not consume a second byte
            ),
        ]

        self.sync += [
            r1.eq(rx_push_t),
            r2.eq(r1),
            r3.eq(r2),
            If(r2 ^ r3,             # either edge: the push toggle flips per byte
                rx_data.eq(rx_data_j),
                rx_valid.eq(1)
            ).Elif(uart.sink.valid & uart.sink.ready,
                rx_valid.eq(0)
            ),
        ]
        self.comb += [
            uart.sink.valid.eq(rx_valid),
            uart.sink.data.eq(rx_data),
        ]

        status = Signal(32)
        self.comb += status.eq((0xC << 24) | (rx_valid << 9) | (valid << 8) | data)

        sr = Signal(32)
        self.sync.jtag += [
            If(jtag.capture,
                sr.eq(status)
            ).Elif(jtag.shift,
                sr.eq((sr >> 1) | (jtag.tdi << 31))
            )
        ]
        self.sync.jtag += If(jtag.update,
            cons_toggle.eq(sr & 1),
            If(sr & 2,                       # bit1: push a byte to the CPU
                rx_data_j.eq((sr >> 8) & 0xFF),
                rx_push_t.eq(~rx_push_t)
            )
        )
        self.comb += jtag.tdo.eq(sr & 1)


class BaseSoC(SoCCore):
    def __init__(self, sys_clk_freq=int(100e6), with_ddr3=False, **kwargs):
        platform = Platform()
        SoCCore.__init__(self, platform, sys_clk_freq,
            cpu_type            = "vexriscv_smp",
            cpu_variant         = "linux",
            uart_name           = "stream",
            uart_fifo_depth     = 16,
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

        self.console = JtagConsole(
            platform = platform,
            uart     = self.uart,
            chain    = 2,     # chain 2 is the one that reliably answers reads here
        )

        # Both the console and the diagnostics live in the JTAG clock domain.
        # uart_name="stream" means no JTAGPHY creates it, so build it here from
        # the console BSCANE2's TCK.
        self.cd_jtag = ClockDomain("jtag")
        self.comb += ClockSignal("jtag").eq(self.console.jtag.tck)
        self.specials += AsyncResetSynchronizer(self.cd_jtag, ResetSignal("sys"))

        self.diag = JtagDiag(
            platform   = platform,
            pll_locked = self.crg.pll.locked,
            uart       = self.uart,
            cpu_pbus   = getattr(self.cpu, "pbus", None),
            sys_rst    = ResetSignal("sys"),
            cpu_rst    = getattr(self.cpu, "reset", None),
            chain      = 3,
        )


def main():
    parser = argparse.ArgumentParser(description="XC7K325T RISC-V Linux SoC")
    parser.add_argument("--build", action="store_true", help="Build Vivado bitstream")
    parser.add_argument("--with-ddr3", action="store_true", help="Enable 1GB DDR3L (requires Bank 32/33 pins)")
    parser.add_argument("--sys-clk-freq", default=100e6, type=float)
    parser.add_argument("--mini-rom", default=None,
                        help="use this binary as the ROM image instead of the LiteX BIOS")
    args = parser.parse_args()

    kwargs = {}
    if args.mini_rom:
        kwargs["integrated_rom_init"] = os.path.abspath(args.mini_rom)
    soc = BaseSoC(sys_clk_freq=int(args.sys_clk_freq), with_ddr3=args.with_ddr3, **kwargs)
    builder = Builder(soc, output_dir="build/litex", csr_json="build/litex/csr.json")
    builder.build(run=args.build)

    # Generate Linux Device Tree directly from LiteX csr.json
    os.system("python3 -m litex.tools.litex_json2dts_linux build/litex/csr.json > build/litex/rv32.dts 2>/dev/null || true")


if __name__ == "__main__":
    main()
