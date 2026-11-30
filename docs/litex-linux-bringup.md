# LiteX Linux 路线（VexRiscv-SMP + Sv32）

自研 `rtl/soc_top.v` 是裸机 RV32I，没有 MMU/特权级/CLINT/PLIC，**无法跑 Linux**。
Linux 走 LiteX 的 VexRiscv-SMP（RV32IMA + Sv32 MMU + L1 I/D cache + CLINT/PLIC）。

## 1. 主机环境（Raspberry Pi，无 Vivado）

装在仓库内的 venv 里，不动系统 Python：

```bash
cd ~/workspace/p2611002
python3 -m venv .venv
. .venv/bin/activate
pip install "git+https://github.com/enjoy-digital/litex" litedram pyserial
pip install meson ninja            # picolibc 用 meson 编译
```

还需要四个 `pythondata-*` 包。**注意**：这台机器到 GitHub 的链路不稳，
`pip install git+...` 会因为子模块（VexRiscv / SpinalHDL / picolibc 源码）克隆失败。
可用的做法是下载 tarball 再本地安装：

```bash
# 1) VexRiscv-SMP 预生成 Verilog（子模块只用于重新生成，不需要）
git clone --depth 1 https://github.com/litex-hub/pythondata-cpu-vexriscv_smp.git /tmp/vxsmp
pip install --no-deps /tmp/vxsmp

# 2) picolibc：pythondata 包本身很小，data 是子模块 -> 单独下源码 tarball
curl -L -o /tmp/pclibc-src.tar.gz \
  https://codeload.github.com/litex-hub/picolibc/tar.gz/refs/heads/litex-ppc-cpu-family-alias
mkdir /tmp/pclibc-tree && tar xzf /tmp/pclibc-src.tar.gz -C /tmp/pclibc-tree --strip-components=1
# pythondata_software_picolibc 的包体可从同一仓库的 tarball 取得
curl -L -o /tmp/pclibc-pkg.tar.gz \
  https://codeload.github.com/litex-hub/pythondata-software-picolibc/tar.gz/refs/heads/master
# ... 解压后 pip install --no-deps，然后把 site-packages 里的 data 软链到 /tmp/pclibc-tree

# 3) compiler_rt 同理（需要源码里的 lib/builtins）
```

软链是这套环境的关键：LiteX 通过 `get_data_mod("software", "picolibc").data_location`
找 picolibc **源码树**，并在 `software/libc/Makefile` 里用 meson 现场编译它。

## 2. 生成门电路（在 Pi 上，不需要 Vivado）

```bash
. .venv/bin/activate
python litex/xc7k325t_linux.py --with-ddr3
```

产物在 `build/litex/`：

| 文件 | 说明 |
| --- | --- |
| `gateware/xc7k325t_linux.v` | SoC 顶层（1 MB） |
| `gateware/VexRiscvLitexSmpCluster_*_Ws.v` | CPU 网表（预生成） |
| `gateware/xc7k325t_linux.xdc` | 76 个引脚 LOC（G22/E21/DDR3 全组）+ 时序约束 |
| `gateware/xc7k325t_linux_rom.init` | BIOS 镜像（ROM 33.62 KiB，52%） |
| `gateware/xc7k325t_linux.tcl` | Vivado 构建脚本（含绝对路径，需改写） |
| `csr.json` / `rv32.dts` | 寄存器映射与 Linux 设备树 |

BIOS 是 LiteX 自带的，`libc_mode` 默认 `minimal`，用 picolibc 编译。

### 关键配置选择

- `uart_name="jtag_uart"`：console 走 JTAG（BSCANE2 USER1），**不需要任何 UART 引脚**。
- `VexRiscvSMP.wishbone_memory = True`：预生成网表只有 `Ldw16/32/64/128`，而我们 32 位 DDR3
  的原生 LiteDRAM 端口是 256 位；LiteX 自身也建议在 PHY 不暴露 byte mask 时改走
  Wishbone/L2 路径（对应 `..._Ood_Wm` 网表）。
- 引脚表与 `constraints/ddr3_pins.xdc` 一致，均已按原理图核对过。

## 3. 构建位流（Windows + Vivado）

LiteX 生成的 tcl 里是 Linux 绝对路径，需要改成本地相对路径后再跑；
并给 `clk50_IBUF` 加 `CLOCK_DEDICATED_ROUTE FALSE`（G22 到 CMT 的布线规则）。

```powershell
vivado -mode batch -source build_litex_win.tcl
```

## 4. Console

LiteX 的 `JTAGPHY` 是 11 位/字节的移位协议（8 位数据 + ready/valid + padding），
可以一次 XVC 事务连续移多帧：

```bash
python scripts/litex_jtag_console.py --timeout 20
python scripts/litex_jtag_console.py --send "help\n" --timeout 10
```

## 5. 仍未完成

- 位流构建（当前阻塞：Vivado 所在的 `V:` 盘未挂载）
- BIOS 启动验证 → 之后才是 OpenSBI + Linux + BusyBox
- `riscv64-linux-gnu-gcc`、`bison`、`flex`、`libssl-dev` 仍缺（`sudo apt install`），编译内核需要
