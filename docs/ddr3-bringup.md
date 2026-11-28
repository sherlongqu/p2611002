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
