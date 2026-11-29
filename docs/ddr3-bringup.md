# DDR3 上板验证记录（XC7K325T-2FFG676）

## 结论速览

| 项目 | 状态 |
| --- | --- |
| DDR3 引脚 | ✅ 71 个，来自厂商 `K7_DDR3.ucf`，已转成 `constraints/ddr3_pins.xdc` |
| MIG IP | ✅ 在 Vivado 2026.2 GUI 内为 `xc7k325tffg676-2` 重新生成（见下"配置要点"） |
| bitstream | ✅ `build/ddr3_test.bit`（11.4 MB），2026-11-29 00:16 |
| 时序 | ✅ WNS **+0.581 ns** / WHS **+0.053 ns**，setup/hold 零失败；仅 2 个 pulse-width 告警 |
| 资源 | 7,094 LUT / 5,862 FF / 76 IOB |
| 上板 | ✅ 经 XVC 烧写成功（`program_hw_devices` 4:23 @ 3.75 MHz） |
| 校准结果 | ⏳ 需看板载 LED（见"观察方法"） |

## 为什么必须重新生成 MIG

厂商 `Shipping Documents_K7` 参考工程里的 `mig_7series_0.xci` 是给 **XC7K70T** 做的：

```
"DEVICE": [ { "value": "xc7k70t" ... } ]
```

而且它的存储时钟是 800 MHz（1250 ps），Vivado 2026.2 已按 AR 67179 收紧允许区间，会报
`Memory Time Period (1250 ps) (800 MHz) is not supported for MIG`。

## 重新生成的配置要点（GUI）

| 页面 | 设置 |
| --- | --- |
| Controller Options | Clock Period **2000 ps (500 MHz)**；PHY:Controller **4:1** |
| | Vccaux_io **1.8V**（此频率下被锁定，不可选 2.0V） |
| | Memory Part **MT41K256M16XX-107**（Components，32-bit） |
| FPGA Options | System Clock **No Buffer**；Reference Clock **Use System Clock** |
| | System Reset Polarity **ACTIVE HIGH** |
| Pin Selection | 71 个引脚从 `mig_a.prj` 自动继承，Validate 后全部通过 |
| Generate | **Global**（非工程流程需要 RTL 源，不是 OOC DCP） |

生成后 `mig_a.prj` 中：

```xml
<TimePeriod>2000</TimePeriod>
<PHYRatio>4:1</PHYRatio>
<InputClkFreq>500</InputClkFreq>
```

即 **`sys_clk_i` 要 500 MHz**（MIG 内部 MMCM ×4÷2 → 1 GHz VCO → 500 MHz PHY + 125 MHz 控制器）。厂商原设计是 `<TimePeriod>1250</TimePeriod>` + `<InputClkFreq>200</InputClkFreq>`（= 时钟÷4），两者规则不同，**必须按生成出来的 `InputClkFreq` 供时钟**，否则 MMCM VCO 超出范围。

## 构建方式（非工程流程，绕开 `read_ip` 重新生成）

在批处理里 `read_ip mig_7series_0.xci` 会触发 IP 重新生成，并复现 k70t/文件投递错误。因此改为**把 GUI 生成的 RTL 当普通源码编译**：

```
test.gen/sources_1/ip/mig_7series_0/mig_7series_0/user_design/rtl/**/*.v   (67 个, 排除 *_sim.v)
test.gen/.../user_design/constraints/mig_7series_0.xdc                    (引脚/时序约束)
+ rtl/vendor/ddr3_rw.v  + rtl/ddr3_test_top.v
```

对应脚本 `scripts/build_ddr3_flat.tcl`。

## 两处必须的时钟豁免

板载只有 50 MHz 晶振，MIG 要 500 MHz，所以是 **MMCM → MMCM 级联**，且 G22 位于 `IOB_X0Y124`，与 placer 选定的 CMT 列不相邻。两个时钟规则必须显式降级，且**只能在综合之后**施加（XDC 在综合前解析，`get_nets clk_50m_IBUF` 会 `No nets matched` 并被丢弃）：

```tcl
set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets clk_50m_IBUF]
```

注意**不要**给 `clk_500m` 那类走 BUFG 的时钟网标 `BACKBONE`：布局能过，但 bitgen 会因 `DRC RTRES-1`（"BACKBONE set but no backbone resources used"）失败。

## 观察方法（没有 ILA 时的唯一手段）

`create_debug_core` 被 BASIC 授权拒绝（`[Common 17-3956]`），所以只能看板载 LED：

| LED | 引脚 | 含义 |
| --- | --- | --- |
| led[0] | **D26** | 亮 = MMCM 未锁定（应灭） |
| led[1] | **C26** | 亮 = DDR3 校准未完成（应灭） |
| led[2] | **B26** | 闪烁 = 厂商读写自检通过（`ddr3_rw.led`，周期约 5e7 个 ui_clk） |

三灯全灭或 led[2] 不闪 = 校准或读写有问题。

## 已知遗留

- `rtl/vendor/ddr3_rw.v` 原文件末尾例化了一个 800 位探针的 `ila_0`，因授权原因已移除；厂商原工程依赖它做波形观测。
- VCCAUX_IO：生成结果 `mig_a.prj` 写 `2.0V`，Summary 页显示 `1.8V`。若校准失败，这一项是第一个要复核的硬件电压假设。
- 无 ILA ⇒ 无法读回 `init_calib_complete`/`error_flag` 的实时状态；如需程序化观测，可后续用 `BSCANE2` 做一个用户指令状态寄存器，经 XVC 读出。

## BSCANE2 状态寄存器（替代 ILA，已上板验证）

BASIC 授权不允许 `create_debug_core`，因此用 ~40 行 user logic 在 `ddr3_test_top.v` 里挂了一个 `BSCANE2`（`JTAG_CHAIN(1)` = USER1，IR 0x02），把内部状态做成 32 位可移位寄存器。

读取方式：不需要 Vivado，用 `bscan_status.py` 经 XVC 直接读：

```
TAP reset -> IR=0x02 -> DR shift 32 -> 解码
```

位定义：

| bit | 含义 |
| --- | --- |
| 0 | init_calib_complete |
| 1 | error_flag（读写不一致） |
| 2 | test_led（厂商通过指示） |
| 3 | mmcm_locked |
| 4 | ui_clk_sync_rst |
| 5 | app_rdy |
| 6 | app_wdf_rdy |
| 9:8 | 读写状态 |
| 17:10 | rd_cnt[7:0] |
| 25:18 | wr_addr_cnt[7:0] |
| 31:28 | magic = 0x1 |

首次上板读数（2026-11-29 01:00）：

```
raw 0x1000004C
init_calib_complete = 0    <-- DDR3 未校准
mmcm_locked         = 1    <-- 500 MHz 时钟正常
ui_clk_sync_rst     = 0    <-- 控制器已出复位
app_rdy             = 0    <-- 控制器不接收命令
```

结论：时钟链路正常，失败点在 DDR3 PHY 校准阶段。

## TCK 与 Vivado 的兼容性（实测）

- 我们自己的短事务（IDCODE/BSCAN 读）在 **15 MHz** 下正常；
- 但 Vivado hw_server 在这块板 15 MHz 下扫描不到器件（`No devices detected`），日志显示它请求 10 MHz、被就近取整到 15 MHz；
- 因此 systemd 单元保持 **`-s 3750000`**（Vivado 烧写用），需要高速读寄存器时再临时调。

## 当前待查：VCCAUX_IO / DCI

生成约束 `mig_7series_0.xdc` 里 71 个 DDR3 引脚全部 `VCCAUX_IO HIGH`（2.0 V，继承自厂商 `mig_a.prj` 的 `<VccAuxIO>2.0V`），而同一份配置在 GUI Summary 里显示 `VCC_AUX IO : 1.8V` —— 两个值互相矛盾，且 DCI 端接要求 VCCAUX_IO=2.0V。

若核心板实际供 1.8 V，则 DCI/VREF 基准错误，可解释校准不完成。下一步：

1. 确认核心板 VCCAUX_IO 实测电压（原理图或万用表量 VCCAUX_IO 引脚）；
2. 1.8 V → 重生成 MIG（VCCAUX_IO=1.8V、关 DCI），或直接改 mig_7series_0.xdc 把 VCCAUX_IO HIGH 改 NORMAL 并把 SSTL15_T_DCI 改 SSTL15 做快速对照实验；
3. 2.0 V → 说明 DCI 配置没问题，转而核对 DDR3 引脚是否与 K70T 参考板一致（本仓库引脚来自 K70T 的 K7_DDR3.ucf），以及 500 MHz 输入经 fabric MMCM 级联的时钟质量。

## 诊断进展（2026-11-29 凌晨）

### 已排除的假设

| 假设 | 方法 | 结果 |
| --- | --- | --- |
| VCCAUX_IO / DCI 配置与板上供电不符 | 把 71 个引脚的 `VCCAUX_IO HIGH`→`NORMAL`、`SSTL15_T_DCI`→`SSTL15`（关 DCI），重编重烧 | `init_calib_complete` 仍为 0，**排除** |
| `sys_rst` 极性接反 | 查生成代码 `parameter RST_ACT_LOW = 0`；本设计驱动 `sys_rst = ~rst_n` | 正常工作时为 0 = 释放复位，**排除** |
| DDR3 引脚与仓库"已核实"列表不一致 | 厂商 UCF 71 脚 vs `litex/xc7k325t_linux.py` | 22 个可比对信号（含全部 DQS_P/N、DM、BA/CKE/CS/ODT/RAS/CAS/WE/RESET）**零差异** |

### 未能实现的诊断（方案 A 的结论）

原计划把 MIG 内部的 `rst_tmp` / `MMCM_Locked_i` 引到 BSCAN 状态字。**Vivado 综合不支持跨模块层级引用**（`Synth 8-36 ... is not declared`），仿真可以、综合不行。要引出来必须改生成 IP 的端口（3 个文件），代价高。

替代方案：用 wrapper 已引出的 `device_temp`（MIG 内置 XADC）判断 MIG 是否在跑。实测该值恒为 **0**，属于"校准完成前不更新"，因此无法区分"PHY 在复位"与"PHY 在训练但失败"。

### 运维发现：hw_server 偶发扫不到链

现象：我们自己的 XVC 客户端读 IDCODE/BSCAN 一切正常，但 Vivado `open_hw_target` 报 `No devices detected`。处理：`systemctl --user restart xvcd-ch347.service` 后立即恢复正常（本次复现一次，重启后烧写成功）。怀疑是长时间多会话后的 CH347/USB 状态残留。

### 下一步候选

1. **核对 DQ/ADDR 引脚**（目前只验证了 DQS/DM/控制组）：从 `引脚原理图/核心板io原理图.pdf` 中提取 DQ0-31 与 ADDR 的球号逐一比对——这是目前唯一未验证且能解释"校准完全不过"的软件侧因素；
2. **量板级供电**：DDR3L 1.35 V/1.5 V、VREF、VTT 端接（TPS51206）是否正常——硬件层原因同样表现为校准不过；
3. 若前两项都正常，再考虑 LiteX/litedram 自带 DDR3 PHY 路线（仓库已为其备好 71 脚），绕开 MIG。

## 原理图核对（2026-11-29，方案 ①）

从 `引脚原理图/核心板io原理图.pdf`（5 页，矢量图）逐区放大读取，与 `K7_DDR3.ucf` 比对：

### BANK14：确认这份 UCF 描述的就是本板

| 网络 | 原理图球号 | 本仓库 XDC |
| --- | --- | --- |
| LED（3 个） | B26 / C26 / D26 | B26 / C26 / D26 ✅ |
| 复位开关 SW1（R5 10k 上拉） | E21 | E21 ✅ |
| 50 MHz 晶振 X1 | G22 | G22 ✅ |

（先前怀疑"厂商 UCF 是 K70T 板的、不适用"，此结论**否定**。）

### BANK33（地址/控制）：球号逐一吻合

A1=AA7、A2=AC8、A4=W8、A7=AD8、A9=AA8、A10=W9、A11=Y7、A12=W10、A13=AB7、A14=Y8、BA1=V9、NRAS=Y11、CKE=Y10、NRST=AF7 —— 全部与 UCF 一致。仅 A6/A8 两行球号被符号框遮挡未能读全。

### 结论

**DDR3 引脚错位可以排除**：BANK14（LED/复位/晶振）、BANK33（地址/控制）以及此前通过 LiteX 列表交叉验证的 BANK32（全部 DQS/DM）都对得上。校准失败的原因不在引脚。

### 剩余可疑项（按优先级）

1. **输入时钟拓扑**：MIG 本次生成的 `InputClkFreq=500`（= 存储时钟 ÷1），而厂商原设计是 `InputClkFreq=200`（800 MHz ÷4）。本设计因此是 50 MHz → MMCM ×20÷2 → 500 MHz → MIG 内部 MMCM，两级级联且牺牲了专用时钟走线。建议重生成 MIG，令输入 = 125 MHz（500÷4），与厂商拓扑同构。
2. **板级供电**：DDR3L 1.35 V/1.5 V、DDR3_VREF、DDR3_VTT（TPS51206）实测电压。


## 根因与修复：IDELAYCTRL 的参考时钟（2026-11-29）

### 现象

``init_calib_complete`` 恒为 0，但 ``mmcm_locked = 1``、``ui_clk_sync_rst = 0``，
即时钟锁定、控制器已出复位，只有 PHY 校准不完成。

### 根因

MIG 在 ``Reference Clock = Use System Clock`` 下生成的代码是：

``````verilog
generate if (REFCLK_TYPE == "USE_SYSTEM_CLOCK")
  assign clk_ref_in = mmcm_clk;      // == sys_clk_i
else
  assign clk_ref_in = clk_ref_i;
endgenerate
``````

也就是说它把**系统时钟直接送进 ``IDELAYCTRL``**（实例名就叫 ``u_idelayctrl_200``），
因此该模式下 ``sys_clk`` 必须是 **200 MHz**。

而 2026.2 的 MIG GUI 把输入时钟周期推导为"存储时钟周期 −1"
（1250→1249、2000→1999、2500→2499），于是 IDELAYCTRL 拿到 800/500/400 MHz，
而所有 ``IDELAYE2`` 的 ``REFCLK_FREQUENCY`` 是 200 MHz。bitgen 因此报 32 条：

``````
[Timing 38-469] The REFCLK pin of IDELAYCTRL .../u_idelayctrl_200 has a clock period
of 2.000 ns (500 MHz) but IDELAYE2 ... has REFCLK_FREQUENCY of 200.000 MHz.
``````

IDELAYCTRL 锁不住 → PHY 一直处于复位 → ``init_calib_complete`` 永远不可能拉高。
这解释了此前所有"引脚对、复位对、电压配置排除掉"却仍然不校准的现象。

厂商参考工程之所以能用，是因为它的 ``mig_a.prj`` 是
``TimePeriod 1250 / InputClkFreq 200 / 4:1``——输入正好是 200 MHz。

### 修复

``scripts/patch_mig_idelay_ref.py``（幂等，**每次在 GUI 里重新生成 IP 后都要重新执行**）：

1. ``mig_7series_0_mig.v``：增加 ``input clk_200_ref``，并把
   ``assign clk_ref_in = mmcm_clk;`` 改为 ``= clk_200_ref;``
2. ``mig_7series_0.v``：把 ``clk_200_ref`` 透传到顶层
3. ``rtl/ddr3_test_top.v``：MMCM 增加一路 ``CLKOUT1 = VCO/5 = 200 MHz``，接到该端口

### 结果

- critical warning：**32 → 0**
- 时序：WNS **+0.631 ns** / WHS **+0.059 ns**，pulse-width 违规也清零
- 上板实测（BSCANE2 状态字）：

``````
init_calib_complete : 1        <- DDR3 校准通过
app_rdy             : 1        <- 控制器接收命令
rw state            : 1(写) -> 3(读) 循环
error_flag          : 0        <- 读写比对无错
device_temp         : 41.3 C   <- MIG 内部 XADC 正常
``````

### 结论

DDR3L 校准与厂商读写自检在 500 MHz（DDR3-1000, 4:1）下通过。
更换电源、VCCAUX_IO、复位极性、引脚等此前的排查对象均与本次故障无关，
真正的阻塞点是 MIG 的 IDELAY 参考时钟配置。
