# LiteX Linux 路线（VexRiscv-SMP + Sv32）

自研 `rtl/soc_top.v` 是裸机 RV32I，没有 MMU/特权级/CLINT/PLIC，**无法跑 Linux**。
Linux 走 LiteX 的 VexRiscv-SMP（RV32IMA + Sv32 MMU + L1 I/D cache + CLINT/PLIC）。

## 1. 当前状态（2026-12-02 09:30）

| 环节 | 状态 |
| --- | --- |
| 门电路生成（在 Pi 上，无 Vivado） | **通过**，产物在 `build/litex/gateware/` |
| 位流 + 上板 | **通过**（源码 12-01 14:50 生成，位流在 Windows 侧 Vivado 构建，仓库里不含 `.bit`） |
| BIOS + SFL 串口启动（JTAG 灌 23 MB） | **通过**，23,014,408 B / 974 s / 23.1 KiB/s / restarts=0 |
| OpenSBI | **通过**，v1.9 的 banner 完整输出 |
| DDR3 | **通过**，内核看到 996 MB / 1 GB 可用 |
| Linux 内核 | **部分通过**：12-02 00:34 那次跑到 16 s；12-02 09:18 那次无任何输出（见 §6.1） |
| BusyBox 用户态 / shell | 未到 |

结论：链路（CH347 → XVC → BSCANE2）和 DDR3 已经不是瓶颈，**卡在「内核起来之前」的
两件事上：DTB 交付（§6.1）和 SBI PMU 非法指令（§6.2）**。

## 2. 主机环境（Raspberry Pi 4B，无 Vivado）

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

构建 Linux 侧还需要 `riscv64-linux-gnu-*`、`dtc`、`cpio`、`bison`、`flex`、`libssl-dev`
（`sudo apt install`），Vivado 只存在于 Windows 主机上。

## 3. 生成门电路（Pi 上，不需要 Vivado）

```bash
. .venv/bin/activate
python litex/xc7k325t_linux.py --with-ddr3          # 只生成源码
python litex/xc7k325t_linux.py --with-ddr3 --build  # 需要本机有 Vivado（没有）
```

产物在 `build/litex/`（`build_info.json` 记录 litex 版本 `efe5473`、参数和产物路径）：

| 文件 | 说明 |
| --- | --- |
| `gateware/xc7k325t_linux.v` | SoC 顶层（约 950 KiB） |
| `gateware/VexRiscvLitexSmpCluster_*_Ood_Wm.v` | CPU 预生成网表（Wishbone 版） |
| `gateware/xc7k325t_linux.xdc` | 76 个引脚 LOC（G22/E21 + DDR3 全组）+ 时序约束 |
| `gateware/xc7k325t_linux_rom.init` | BIOS 镜像（64 KiB ROM 区域，十六进制文本 77,481 B） |
| `gateware/xc7k325t_linux.tcl` | Vivado 构建脚本（含绝对路径，需改写） |
| `csr.csv` / `rv32.dts` | 寄存器映射与 Linux 设备树 |

### 关键配置选择

- **没有 UART 引脚**：`uart_name="stream"` 只留一个内部 UART，console 由
  `JtagConsole` 在 BSCANE2 上自己实现（§4）。不用 LiteX 的 `jtag_uart`/JTAGPHY，
  因为 JTAGPHY 的发送路径在这块板上永远不释放字节。
- `VexRiscvSMP.wishbone_memory = True`：预生成网表只有 `Ldw16/32/64/128`，而 32 位
  DDR3 的原生 LiteDRAM 端口是 256 位；LiteX 自身也建议在 PHY 不暴露 byte mask 时
  改走 Wishbone/L2 路径（对应 `..._Ood_Wm` 网表）。
- `sys_clk_freq = 100 MHz`，DDR3 用 `s7ddrphy.K7DDRPHY` + `MT41K256M16`（2 片
  MT41K256M16TW-107:P，32 位，共 1 GB），4 相。
- 引脚表与 `constraints/ddr3_pins.xdc` 一致，均已按原理图核对过。

## 4. Console：BSCANE2 USER2（`JtagConsole`）

LiteX 的 JTAGPHY 发送路径在这块板上不工作（TX FIFO 的 valid 一直是 1，PHY 侧从不
弹出），所以 `litex/xc7k325t_linux.py` 里直接接管 UART 的两个 stream，在 **USER2**
上开了一个私有 JTAG 链（`JtagDiag` 在 USER3）：

```
host -> target，256-bit DR，LSB first：
    bits[7:0]     命令：0x01 = 消费一个 TX 字节；0xB0 = burst 推入
    bits[15:8]    burst 长度 0..30
    bits[255:16]  burst 数据
target -> host，32-bit capture：
    [31:24] magic 0xC, [9] rx_busy, [8] byte_ready, [7:0] byte
```

一条 32-bit scan 约 0.86 ms，按字节搬 23 MB 太慢；256-bit scan 只多花约 0.67 ms，
所以下行一次带 30 字节。实测整体约 **23 KiB/s**。

两条踩过的坑：

- **USER 只选一次**：每次 scan 都重置 TAP 会把数据弄坏。
- **命令必须整 256-bit 移入**，否则主机位落到高半部，设备永远解不出命令。
- 零长度 burst 曾经会把 console 永久卡死（drain 计数器只在 `len==1` 时清零），
  `litex/xc7k325t_linux.py` 里已修（`busy.eq(burst_len_j != 0)`），**尚未提交**。

用法：

```bash
python scripts/litex_jtag_console.py --timeout 20        # 读 20 s
python scripts/litex_jtag_console.py --send "help\n" --timeout 10
python scripts/litex_jtag_console.py --interactive
```

状态字 magic 不是 0xC 就说明位流不对/没加载；bridge 在 `xvcd-ch347.service`
（user unit，`127.0.0.1:2542`）。

## 5. 把镜像送进板子：SFL serial boot

BIOS 的串口启动协议（LiteX 自带）走同一个 console：

| 命令 | 值 | 说明 |
| --- | --- | --- |
| `SFL_CMD_ABORT` | 0x00 | 结束本次会话，回到 console |
| `SFL_CMD_LOAD` | 0x01 | 带地址 + 数据的写入帧（CRC16），成功回 `K` |
| `SFL_CMD_JUMP` | 0x02 | 跳到地址执行 |

- 帧长 251 字节（帧格式与 `litex_term` 的 `SFLFrame` 逐字节一致，已核对）。
- **单次会话上限约 1.2 MB（≈90 s）**：之后设备报 frame timeout，且是确定性的，
  不是链路抖动。所以大镜像必须分块，每块一个会话、用 `ABORT` 收尾。
- `scripts/litex_sfl_resume_boot.py` 在这个基础上做「断点续传」：记下最后确认的
  偏移，失败就 `ABORT`、重进 serial boot 从该偏移继续，`restarts` 计数。
- 实测（12-02 09:02→09:18）：`fw_payload.bin` **23,014,408 B 一次灌完，974 s，
  23.1 KiB/s，restarts=0**，跳到 `0x40000000`。

`build/linux/fw_payload.bin` 是 OpenSBI 的原生 fw_payload（不是手工拼接）：

```
0x40000000  fw_jump（535,008 B，含 OpenSBI 的 FDT）
0x40400000  Linux Image（18,820,096 B，内建 initramfs）
0x42200000  ← OpenSBI 交给内核的 a1（DTB 地址），文件里没有这一段
```

## 6. 尚未完成 / 已知问题

### 6.1 DTB 没有随镜像送进去（当前首要问题）

`fw_payload.bin` 只覆盖 `0x40000000..0x415f2c08`，而 OpenSBI 打印的
`Domain0 Next Arg1` 是 **0x42200000**（比文件末尾高约 12 MB）。全文件唯一的
FDT（`d00dfeed`）在 `0x4003f020`，是 OpenSBI 自己用的那份，不是给内核的。

12-02 09:18 那次的症状正好对应：OpenSBI banner 全部打印完，之后**一个字节都没有**，
`JtagConsole` 的 magic 仍为 0xC（位流和 console 都正常），读 5 s 得 0 字节。
没有有效 DT 时内核在 earlycon 之前就死掉，所以是「静默」而不是 panic。

要么在 `JUMP` 之前把 `build/linux/rv32_boot.dtb` 单独 LOAD 到 `0x42200000`
（2.5 KB，几十毫秒的事），要么重编 fw_payload 时用 `FW_FDT_PATH` /
`FW_PAYLOAD_FDT_ADDR` 把 DT 和内核的期望地址对齐。**这是下一次上传前必须先定下来的事**，
否则再灌 23 MB 还是同样的静默。

### 6.2 SBI PMU 非法指令

12-02 00:34 的日志（`/tmp/boot_rv32.log`）里内核跑到 16.1 s：

```
riscv-pmu-sbi: SBI PMU extension is available
Oops - illegal instruction [#1]
epc : pmu_sbi_starting_cpu+0x4c/0x114
Kernel panic - not syncing: Fatal exception in interrupt
```

VexRiscv 核不接受这条 SBI PMU 路径。改法是把 `CONFIG_RISCV_PMU_SBI` 关掉
（保留 `CONFIG_RISCV_PMU` / `RISCV_PMU_LEGACY`），12-02 09:23 起正在按这个配置重编
`Image`，**还没验证**。

### 6.3 initramfs 曾经无效

00:34 那次还报了 `Initramfs unpacking failed: invalid magic at start of compressed
archive`——外部 initrd 的地址/内容对不上。现在改成把 rootfs 编进内核：
`CONFIG_INITRAMFS_SOURCE="build/linux/rootfs"`（gzip），不再依赖启动时额外加载
initrd，这条路已经绕开了。

### 6.4 上传带宽

23 KiB/s 意味着 23 MB 要 16 分钟，每次试错代价很高；试错前先把 §6.1 定死。

## 7. 日志与脚本索引

| 路径 | 用途 |
| --- | --- |
| `scripts/litex_jtag_console.py` | XVC + JTAG console 客户端（读写、burst） |
| `scripts/litex_sfl_upload.py` | 分块 SFL 上传（每块一个会话） |
| `scripts/litex_sfl_resume_boot.py` | 断点续传 + 最后 JUMP + follow |
| `scripts/litex_sfl_chunk_boot.py` | 早期的固定分块版本 |
| `scripts/litex_boot_payload.py` | serial boot 会话封装（进入/退出/跟随） |
| `scripts/litex_ddr_stream.py` | DDR 读写流（早期 DDR 验证用） |
| `build/litex/litex.log` | 门电路生成日志 |
| `/tmp/kbuild*.log` | 内核编译日志（最新 `kbuild7.log`） |
| `/tmp/boot_rv32.log` | 12-02 00:34 那次启动（跑到内核 16 s 后 panic） |
| `/tmp/boot_v2.log` | 12-02 09:18 那次启动（OpenSBI 后静默） |
