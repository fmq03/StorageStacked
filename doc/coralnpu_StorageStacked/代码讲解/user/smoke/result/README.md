# SMOKE：运行后到哪里看结果

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../../../coralnpu_StorageStacked/)。
源码：[user/smoke](../../../../../../coralnpu_StorageStacked/user/smoke)。

本页介绍 CoralNPU SMOKE 的结果读法。先找到本次运行，检查总报告、输入配置和任务摘要，再按需要追踪日志、事务和波形。文件是否齐全取决于运行完成的阶段。

当前 CoralNPU 结果按 `config/`、`logs/`、`build/`、`traces/`、`checks/` 和 `views/` 分类，顶层保留 `report.md` 与 `summary.json`。表中使用文件名说明内容，具体分类见下文。

## 打开自己这次的结果

在 `coralnpu_StorageStacked/user/` 运行任务后，可按以下路径查看结果：

```bash
./run.sh smoke --output result/reading-01
cat smoke/result/reading-01/config/input.json
cat smoke/result/reading-01/config/npu_model.json
cat smoke/result/reading-01/report.md
cat smoke/result/reading-01/summary.json
```

先看 `input.json`，确认这次实际用了哪些设置。`report.md` 适合阅读，
summary 给出最终结论。运行失败时，文件可能尚未生成齐，先看失败阶段再决定打开哪个日志。

## 先看这几个文件

1. 打开 report.md 看运行结论和输出位置。
2. 检查 summary.json 的完整状态，再看 `checks/completion.json` 中的设备退出原因。
3. 查看 `checks/smoke_summary.json` 中的实际输入、输出与期望值。
4. 比较不同配置时，检查 `config/npu_model.json` 中的实际容量和读延迟，再用 `summary.json` 中的 `completion.cycles` 计算内核耗时。
5. 追踪外部访存时，从 `traces/transactions.csv` 查看地址，再关联 AXI、UCIe 与 MEMSIM 记录。

即使程序退出码是 0，或 `completion.json` 显示设备已结束，也要等 `summary.json` 的完整检查结果。

## 每次运行常见的文件

| 文件或目录 | 看什么 |
| --- | --- |
| `smoke_summary.json` | 加一程序的输入、实际输出和检查结果。 |
| `input.json` | 运行时保存的输入配置；先看它，确认自己没有打开旧结果。 |
| `resolved.json` | 运行所需的 architecture、程序路径、模型信息等解析结果。 |
| `environment.json` | 本次运行使用的环境与工具信息。 |
| `build/` | 用户程序、生成头文件及运行器选择记录；具体文件由平台编译流程决定。 |
| `build.log` | 平台检查、用户编译及解析阶段日志；编译失败先看这里。 |
| `run.log` | 设备/主机程序输出、仿真器信息和异常；运行失败先看这里。 |
| `validation.log`、`verification.log` | 结果与链路校验过程日志；数值或协议失败时查看。 |
| `completion.json` | 设备何时结束、为什么结束；这还不是整次运行的最终结论。 |
| `summary.json`、`report.md` | `summary.json` 给出最终检查状态，`report.md` 方便人阅读。 |
| `config.json`、`ucie_config.json`、`memsim_config.json` | 仿真器、编译链路、存储模型的实际配置记录；与`input.json` 对照，确认参数实际用了什么。 |
| `transactions.csv` | 每笔请求的地址、长度、拆分段数，以及从接收到把结果交回程序的时间。 |
| `axi_events.csv`、`axi256_handshakes.csv` | AW、W、B、AR、R 五类信号的记录；可查看请求何时被接收、结果何时返回。 |
| `axi_first_200ns_cycles.csv`、`axi_flit_path.csv` | 前段周期视图、AXI 到 flit 路径的关联记录。 |
| `axi_wave.vcd`、`axi_view.gtkw`、`axi_overview.svg` | 信号波形、GTKWave 查看配置和总览图。 |
| `ucie_flits.csv`、`ucie_soc.csv`、`ucie_mem.csv`、`flit_pairs.csv` | UCIe 上传送的小包（flit），以及两端发送和接收的对应记录。 |
| `aou_events.csv`、`aou_messages.csv`、`aou_summary.json` | AXI over UCIe 消息、事件与汇总。 |
| `aou_check_summary.json`、`link_check_summary.json`、`check_summary.json`、`protocol_summary.json` | 各项检查的结果；整次运行是否通过，仍要看最终的 `summary.json`。 |
| `memsim_bridge.csv`、`memsim_bridge_summary.json`、`memsim_check.json` | 公共后端与存储模型之间的请求/响应及检查。 |
| `memsim_commands.csv`、`memsim_core.json`、`memsim_stats.txt` | 存储命令、核心配置/状态与统计。 |
| `memsim_dfi.csv`、`memsim_dfi_signals.csv`、`memsim_image.csv`、`memsim_journeys.json` | DFI 交互、实际内存镜像与请求轨迹，用于追踪数据去向。 |
| `memsim_view.html`、`memsim_data/` | 存储过程的可视化页面与配套数据。 |
| `trace_view.html`、`trace_flits_data/`、`trace_paths_data/`、`view_store.js` | 链路浏览页面和分片数据；阅读时需要保留配套目录。 |
| `wave_audit/` | 波形审计的中间结果与检查记录。 |

## 核对设备模型和程序

| 文件或目录 | 看什么 |
| --- | --- |
| `build/rtl.json` | `rtl` 记录 L0 开关、生效容量和两块 TCM 容量。`layout` 给出地址布局，`target` 和 `model` 标识所选 RTL。 |
| `build/model_parameters.h` | `KP_enableFetchL0` 为真时，`KP_fetchCacheBytes` 表示 L0 容量，单位为字节。`KP_itcmSizeKBytes` 和 `KP_dtcmSizeKBytes` 的单位为 KiB。 |
| `config/npu_model.json` | 设备实际采用的 `fetch_l0_enabled`、`fetch_l0_kib`、`itcm_kib`、`dtcm_kib` 以及 `itcm_latency_cycles`、`dtcm_latency_cycles`。 |
| `traces/npu_requests.csv` | NPU 外部请求与响应，含序号、原生 ID、AXI ID、数据和掩码。片上取指和数据读取不在此列。 |
| `build/program.elf` | 由 CoralNPU 加载的 RV32 程序。 |
| `build/simulator.path` | 运行入口选中的 coralnpu_sim 路径。 |

默认配置中，`config/input.json` 的 `npu.fetch_l0_kib` 为 1，`build/model_parameters.h` 中的 `KP_fetchCacheBytes` 为 1024。由于 `KP_enableFetchL0` 为 `false`，`config/npu_model.json` 中的生效容量为 0 KiB。两项读取延迟均为 1 个 NPU 周期。

以 500 MHz、ITCM 8 KiB、DTCM 32 KiB、L0 关闭的默认 SMOKE 为例，实测完成周期数为 308。内核仿真时间为 308 ÷ 500 = 0.616 μs。

## 这次运行重点看什么

当前默认输入为 41，期望加一结果为 42。
CoralNPU 示例由设备写入并读回一个输入字；Vortex 示例由 CPU 上传输入数组，再由 GPU 各组加一、CPU 检查整个数组。
实际地址、访问大小和传输数量以原生请求与 AXI 记录为准。程序读写一个 32 位字，设备仍按 16 字节块发出请求。

```mermaid
flowchart LR
  A["这次运行的输入设置"] --> B["编译与运行日志"] --> C["计算完成记录"] --> D["返回数据 + 协议检查"] --> E["summary.json / report.md"]
```

## 读数字时先看三件事

1. **字段在哪个文件？** 同名 passed 在 completion 与 summary 中覆盖的范围不同。
2. **时间从哪里开始算？** `tick_fs` 是设备结束时的仿真时刻。计算内核耗时用 `completion.cycles` 除以 `npu.clock_mhz`，单位为 μs。
3. **数的是哪种请求？** 一笔对齐的 16 字节 NPU 原生外部请求对应一个 AXI burst。`axi.burst_beats` 决定这个 burst 有几个数据拍。

SMOKE 先对照实际输入与输出：默认 41→42。
CoralNPU 的核心数据访问是四笔；Vortex 还涉及主机上传、GPU 执行和回读，
其请求数量不能直接套用 NPU 的四笔。

## 怎样追查一笔读写

CoralNPU 从 npu_requests.csv 的 sequence、wire_id 和地址开始。
transactions.csv 的 substream 保存原生 sequence，id 是传输用 AXI ID。

再去 axi_events.csv 找对应地址通道与 R/B 返回，
需要看停顿时，打开同一时间区间的 axi_wave.vcd。
用 UCIe 与 mem_sim 的关联记录继续向后追，不要仅用两份 CSV 的行号相等来配对。

请求 ID 可能在完成后再次使用。追查时要同时看读写方向、发生时间和原请求序号。
如果数据分别以字节串、整条总线的十进制值或浮点数显示，应先统一地址和字节顺序，再进行比较。

## 文件不全时先查哪里

| 最后完成的阶段 | 可能已有 | 下一步 |
|---|---|---|
| 本次保存的配置 | input.json、初始报告 | 看终端和 build.log |
| 编译 | build 中的程序 | 看运行阶段是否启动、run.log 是否报错 |
| 设备结束 | completion 和原始日志 | 等待或排查独立校验 |
| 完整校验 | summary、任务摘要与报告 | 检查最终 passed 及各项检查 |

可视化网页依赖同目录下的数据分片和 JS；复制分享时保留它们的相对位置。
比较实验时，先核对 `config/input.json`，确保除待测参数外，任务输入、时钟和存储链路的设置一致。
