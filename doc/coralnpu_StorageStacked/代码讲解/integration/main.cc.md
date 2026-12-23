# main.cc：仿真从哪里启动

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
源码：[integration/main.cc](../../../../coralnpu_StorageStacked/integration/main.cc)。

`main.cc` 提供 SystemC 仿真入口：读取解析后的配置，检查模型参数，创建运行模块并推进仿真，结束时记录设备状态。下文依次说明调用参数、执行顺序、时间推进和结果判断。

## 调用接口

正常运行时，命令格式为 `coralnpu_sim resolved.json output-directory`。
user/run.sh 在结果目录中执行它，因此输出目录通常传 `.`。
`--check` 只打印可用运行模式，不加载 ELF，也不等于通过一次计算测试。

## sc_main 的工作顺序

| 步骤 | 动作与目的 |
| --- | --- |
| 设置时间单位 | 将 SystemC 时间分辨率设为 1 fs。 |
| 读取 JSON | 读取 architecture 配置和 kernel 路径，并填充 ConfigParams。 |
| 转换时钟 | 将 AXI 周期（ns）乘以 1000000 换算为 fs；NPU 周期按 1000000000 / clock_mhz 计算，单位为 fs。 |
| 读取 burst | 读取 architecture.axi.burst_beats；未指定时使用 4，并将实际值写入 config.json。 |
| 核对 UCIe | 运行配置中的四项 UCIe 参数必须与当前平台的编译值一致；不一致时会报错。 |
| 核对 RTL | 调用 `coralnpu_configuration()`，检查 ITCM 和 DTCM 容量、L0 开关与生效容量，并确认 RVV 和浮点运算已启用。 |
| 读取 TCM 延迟 | `readLatency` 分别读取 `architecture.npu.itcm_latency_cycles` 和 `architecture.npu.dtcm_latency_cycles`，各自默认 1，范围为 1～256 个设备周期。 |
| 写出实际配置 | `ucie_config.json` 记录链路编译参数，`config.json` 记录实际时钟、地址窗口等配置。 |
| 创建 Demo | 创建 NPU AXI 主端、公共存储、时钟复位及监视器。主端设置 TCM 读延迟并写出 `npu_model.json`，再装载 ELF。 |
| 推进仿真 | 每轮最多推进 100000000 fs（100 ns），直到设备完成或达到 max_ticks。 |
| 判断完成 | 设备必须已 done，且 mailbox 的值必须为 0x600d0000。 |
| 保存并退出 | 写入 completion.json；成功时调用 Demo.finish 导出链路结果，并根据运行结果返回 0 或 1。 |

## 输出怎样理解

`completion.json` 记录 passed、code、cause、tick_fs、cycles 和 mailbox。
设备超时或异常时返回失败，异常详情写入运行日志。
这里的 passed 只表示设备正常结束。`run.sh` 随后还会运行独立的数据和链路校验，生成最终的 `summary.json`。

```mermaid
flowchart TD
  A["resolved.json + ELF"] --> B["核对参数并创建 Demo"] --> C["推进 SystemC"]
  C --> D{"设备完成或超时？"}
  D -->|尚未| C
  D -->|结束| E["mailbox 判断"] --> F["completion.json"]
  E -->|成功| G["Demo.finish 导出链路记录"]
```

## 从 resolved 到实际模型逐项追踪

用户 JSON 的 `memsim.scale` 先被运行入口整理成
`resolved.json` 中的 `architecture.memory.scale`，
再由本文件写入 `p.memsim_scale`，最后交给公共后端。
类似地，`npu.clock_mhz` 会整理为 `architecture.device_clock_mhz`，再换算为 fs 周期。

以 4 KiB 的取指 L0 为例，`architecture.npu.fetch_l0_enabled` 为 `true`，`fetch_l0_kib` 为 4。若设备库只含 1 KiB 的 L0，`sc_main` 会在创建 `Demo` 前报错。关闭 L0 时，模型报告的生效容量为 0，输入中保留的容量值供开启时使用。

核对读延迟时，先看 `config/resolved.json` 的 `architecture.npu`，再看 `config/npu_model.json` 中的两项周期数。前者是传入的设置，后者是 [Master](axi_master.cc.md) 调用 `coralnpu_configure_tcm` 并核对端口后的结果。

## 运行循环为什么分小步

主循环每次最多推进 100 ns，随后检查设备是否 done、是否到达时间上限。
“每次推进 100 ns”是外层检查步长，不是设备时钟；
默认 NPU 时钟是 2 ns，SystemC 在这段推进中仍会处理各个时钟事件。

正常完成时，`checks/completion.json` 的 `tick_fs` 是设备结束时的绝对仿真时刻 `doneTick`。比较 NPU 内核耗时，用 `cycles` 除以 `npu.clock_mhz`，单位为 μs。
达到 watchdog 上限却未完成时记录超时；修改超时值前先确认有没有不再返回的请求。

## 怎样判断运行成功

1. 文件和参数能加载；
2. 设备 done，且 mailbox 为 `0x600d0000`；
3. 外层入口继续核对实际计算与完整存储链路。

本文件负责前两项检查和运行记录收尾。最终的 `summary.json` 由后续完整校验生成。
