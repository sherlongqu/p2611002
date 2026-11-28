# Bring-up 总结（2026-11-28 / 29）

本轮完成了调试通路建设并把第一个 bitstream 送上板；DDR3 校准尚未通过，但已逐项排除三类原因。
详细过程与证据见 [ddr3-bringup.md](ddr3-bringup.md)。

## 状态一览

| 项目 | 状态 | 说明 |
| --- | --- | --- |
| JTAG 链路（CH347） | ✅ 可用 | 3.75 MHz，IDCODE `0x43651093`，BYPASS 回显自检通过 |
| XVC 桥接（Vivado 直连） | ✅ 可用 | Vivado 2026.2 识别为 `xc7k325t_0` / `xc7k325t` |
| 状态寄存器观测（BSCANE2） | ✅ 可用 | USER1（IR 0x02）32 位状态字，经 XVC 读取，不依赖 Vivado |
| DDR3 MIG IP | ✅ 已重生成 | 为本板 500 MHz / 4:1 / `MT41K256M16XX-107` |
| DDR3 bitstream | ✅ 已生成并上板 | WNS **+0.581 ns**、WHS **+0.053 ns**，setup/hold 干净 |
| DDR3 校准 | ❌ 未通过 | `init_calib_complete = 0`，`app_rdy = 0`；`mmcm_locked = 1` |
| ILA 波形 | ⛔ 受授权限制 | BASIC 授权不含 `create_debug_core` |

## 一、调试通路（已完成）

实验室主机（Raspberry Pi 4B, aarch64）通过 CH347 接核心板 JTAG，主机上运行一个 XVC 服务
（`xvcd_ch347`，本地回环 2542 端口）。工作站的 Vivado 通过 SSH 隧道连到该端口，即
可在 Hardware Manager 里直接 program / 调试，不需要在 Pi 上跑 hw_server。

实测：

```
open_hw_target -xvc_url 127.0.0.1:2542
→ hw_devices = xc7k325t_0,  IDCODE = 01000011011001010001000010010011 (0x43651093)
```

> 该器件的原始 IDCODE 是 `0x43651093`（高 4 位是 die stepping），
> 器件表里的 `0x03651093` 是掩掉高半字节后的形式，两者都对。

桥接程序相对上游做了 7 处修改（接口自动探测、`sys/io.h` 条件编译、数组越界、
`writeTDI` 的 TMS 尾部、按连接懒打开、`-s 0` 语义、按 VID/PID 重新枚举），
其中 **`writeTDI` 的 TMS 尾部** 是必须的：纯数据移位若在最后一位拉高 TMS，
TAP 会提前离开 Shift-DR，ILA 一类的数据读取会整体错位。

## 二、BSCANE2 状态寄存器（替代 ILA）

BASIC 授权不允许 `create_debug_core`，因此在 `rtl/ddr3_test_top.v` 中挂了一个
`BSCANE2`（`JTAG_CHAIN(1)` = USER1），把内部状态做成 32 位可移位寄存器：

| bit | 含义 |
| --- | --- |
| 0 | `init_calib_complete` |
| 1 | `error_flag`（读写不一致） |
| 2 | `test_led`（读写自检通过指示） |
| 3 | MMCM 锁定（50 → 500 MHz） |
| 4 | `ui_clk_sync_rst` |
| 5 | `app_rdy` |
| 6 | `app_wdf_rdy` |
| 9:8 | 读写状态机 |
| 21:10 | MIG XADC `device_temp` |
| 25:22 | `rd_cnt[3:0]` |
| 31:28 | magic `0x1` |

读取：`python scripts/bscan_status.py <host> <port>`（TAP reset → IR=0x02 → 32 位移位）。

## 三、DDR3 现状

`init_calib_complete = 0` 且 `app_rdy = 0`，但 MMCM 锁定、控制器已出复位，
说明失败发生在 PHY 校准阶段。已排除：

| 假设 | 排除方式 |
| --- | --- |
| VCCAUX_IO / DCI 与板上供电不符 | 71 引脚 `VCCAUX_IO HIGH→NORMAL`、`SSTL15_T_DCI→SSTL15`，重编重烧后结果不变 |
| `sys_rst` 极性接反 | 生成代码 `RST_ACT_LOW = 0`，本设计驱动 `~rst_n`（正常工作时为 0 = 释放） |
| DDR3 引脚错位 | 与核心板原理图逐一核对：BANK14（LED `B26/C26/D26`、复位 `E21`、晶振 `G22`）、BANK33（A1/A2/A4/A7/A9~A14、BA1、RAS、CKE、NRST）、BANK32（全部 DQS/DM）均吻合 |

剩余两个可疑项：

1. **输入时钟拓扑**。本次 MIG 生成的 `InputClkFreq = 500`（= 存储时钟 ÷1），
   而厂商参考设计是 ÷4（800 MHz → 200 MHz）。当前实现为
   50 MHz → MMCM ×20÷2 → 500 MHz → MIG 内部 MMCM，两级级联且放宽了专用时钟走线。
   计划：重生成 MIG 使输入 = 125 MHz（500 ÷4），与参考拓扑同构。
2. **板级供电**。DDR3L 的 1.35 V / 1.5 V、`DDR3_VREF`（约 0.75 V）、`DDR3_VTT`
   （TPS51206 端接）实测值尚未测量。

## 四、环境约束（踩过的坑）

| 现象 | 原因 / 处理 |
| --- | --- |
| `create_debug_core` 被拒 | BASIC 授权不含 debug core；改用 BSCANE2 方案 |
| MIG 复用厂商 `.xci` 失败 | 该 `.xci` 面向 XC7K70T 且存储时钟 800 MHz，超出当前允许区间（AR 67179）；需在 GUI 内为本器件重生成 |
| 批处理 `read_ip` 失败 | 会触发 IP 重新生成并复现器件不匹配/文件投递错误；改为直接编译 GUI 生成的 RTL |
| `place_design` 报 `IO Clock Placer failed` | G22 与 MMCM 不在同一 CMT 列；对 `clk_50m_IBUF` 施加 `CLOCK_DEDICATED_ROUTE FALSE`，且**必须在综合之后**（XDC 早于综合会静默丢弃） |
| bitgen 报 `DRC RTRES-1` | 不要给走 BUFG 的 500 MHz 网络标 `BACKBONE` |
| XDC 里 `BACKBONE` 无效 | 见上：net 名在综合前不存在 |
| Vivado 扫不到器件（`No devices detected`） | 提高 XVC TCK 到 15 MHz 后出现；Vivado 侧保持 3.75 MHz 即可。若仍失败，重启 XVC 服务可恢复（长时间多会话后的 CH347/USB 状态残留） |

## 五、复现步骤

```bash
# 1) 板级引脚（已随仓库提供）
constraints/ddr3_pins.xdc      # 71 个 DDR3 引脚（源自厂商 UCF）
constraints/ddr3_test.xdc      # clk G22 / rst E21 / led B26,C26,D26

# 2) 在 Vivado GUI 中为本器件生成 MIG（设置见 docs/ddr3-bringup.md），
#    然后把生成的源码放到：
#      mig_gen/mig_7series_0/user_design/rtl/**
#      mig_gen/mig_7series_0/user_design/constraints/mig_7series_0.xdc

# 3) 出 bitstream
vivado -mode batch -source scripts/build_ddr3_flat.tcl

# 4) 烧写（工作站侧，经 XVC）
vivado -mode batch -source scripts/program_ddr3.tcl

# 5) 读状态寄存器
python scripts/bscan_status.py 127.0.0.1 2542 --loop 3
```

## 六、文件索引

| 文件 | 用途 |
| --- | --- |
| `rtl/ddr3_test_top.v` | DDR3 bring-up 顶层（时钟、MIG 例化、BSCANE2 状态字） |
| `rtl/vendor/ddr3_rw.v` | 厂商读写自检逻辑（已去除其内置 ILA 例化） |
| `constraints/ddr3_pins.xdc` | 71 个 DDR3 引脚 |
| `constraints/ddr3_test.xdc` | 板级 clk/rst/led 引脚 |
| `scripts/build_ddr3_flat.tcl` | 非工程流程构建（MIG RTL 当普通源码） |
| `scripts/bscan_status.py` | 经 XVC 读 BSCANE2 状态字 |
| `scripts/crosscheck_pins.py` | MIG 引脚 vs LiteX 引脚表交叉核对 |
| `docs/ddr3-bringup.md` | 详细过程、证据、逐项排除记录 |

## 七、下一步

1. 测量 DDR3 供电与 VREF/VTT；
2. 按 ÷4 输入时钟重生成 MIG（125 MHz），复测校准；
3. 校准通过后，用现有的 BSCANE2 通路把读写自检的结果读出来，再考虑 ILA（需授权）或继续使用自建观测通路。
