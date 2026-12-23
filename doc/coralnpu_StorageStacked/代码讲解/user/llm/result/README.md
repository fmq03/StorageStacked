# LLM：运行后到哪里看结果

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../../../coralnpu_StorageStacked/)。
源码：[user/llm](../../../../../../coralnpu_StorageStacked/user/llm)。

本页介绍 CoralNPU TinyLLM 的结果读法。先找到本次运行，检查总报告、输入配置和任务摘要，再按需要追踪日志、事务和波形。文件是否齐全取决于运行完成的阶段。

当前 CoralNPU 结果按 `config/`、`logs/`、`build/`、`traces/`、`checks/` 和 `views/` 分类，顶层保留 `report.md` 与 `summary.json`。表中使用文件名说明内容，具体分类见下文。

## 打开自己这次的结果

在 `coralnpu_StorageStacked/user/` 运行任务后，可按以下路径查看结果：

```bash
./run.sh llm --output result/reading-01
cat llm/result/reading-01/config/input.json
cat llm/result/reading-01/config/npu_model.json
cat llm/result/reading-01/report.md
cat llm/result/reading-01/summary.json
```

先看 `input.json`，确认这次实际用了哪些设置。`report.md` 适合阅读，
summary 给出最终结论。如果运行失败，部分文件可能尚未生成。先确认失败发生在哪个阶段，再查看对应日志。

## 先看这几个文件

1. 打开 report.md 看运行结论和输出位置。
2. 检查 summary.json 的完整状态，再看 `checks/completion.json` 中的设备退出原因。
3. 查看 `checks/llm_summary.json` 的生成 token、模型数值比较和 KV/中间结果检查。
4. 比较不同配置时，检查 `config/npu_model.json` 中的实际容量和读延迟，再用 `summary.json` 中的 `completion.cycles` 计算内核耗时。
5. 追踪外部访存时，从 `traces/transactions.csv` 查看地址，再关联 AXI、UCIe 与 MEMSIM 记录。

即使程序退出码为 0，或 `completion.json` 显示设备已结束，也要以 `summary.json` 中的完整检查结果为准。

## 每次运行常见的文件

| 文件或目录 | 看什么 |
| --- | --- |
| `llm_summary.json` | 汇总实际生成的 token、模型输入、独立数值比较和推理检查结果。 |
| `input.json` | 运行时保存的输入配置；先看它，确认自己没有打开旧结果。 |
| `resolved.json` | 保存运行所需的 architecture、程序路径和模型信息等解析结果。 |
| `environment.json` | 本次运行使用的环境与工具信息。 |
| `build/` | 保存用户程序、生成的头文件和运行器选择记录；具体文件取决于平台构建流程。 |
| `build.log` | 平台检查、用户编译及解析阶段日志；编译失败先看这里。 |
| `run.log` | 记录设备或主机程序的输出、仿真器信息和异常；运行失败时先查看此日志。 |
| `validation.log`、`verification.log` | 记录结果和链路校验过程；数值或协议检查失败时查看。 |
| `completion.json` | 记录设备的结束时间和原因，但不能代表整次运行的最终结论。 |
| `summary.json`、`report.md` | `summary.json` 记录最终检查状态；`report.md` 以便于阅读的形式汇总结果。 |
| `config.json`、`ucie_config.json`、`memsim_config.json` | 分别记录仿真器、编译链路和存储模型的实际配置；可与 `input.json` 对照确认参数是否生效。 |
| `transactions.csv` | 记录每笔请求的地址、长度、拆分段数，以及请求从接收到结果返回程序的时间。 |
| `axi_events.csv`、`axi256_handshakes.csv` | 记录 AW、W、B、AR、R 五类信号，可用于查看请求何时被接收以及结果何时返回。 |
| `axi_first_200ns_cycles.csv`、`axi_flit_path.csv` | 前段周期视图，以及 AXI 事务与 flit 路径的关联记录。 |
| `axi_wave.vcd`、`axi_view.gtkw`、`axi_overview.svg` | 信号波形、GTKWave 查看配置和总览图。 |
| `ucie_flits.csv`、`ucie_soc.csv`、`ucie_mem.csv`、`flit_pairs.csv` | 记录 UCIe 上传输的小包（flit），并对应两端的发送和接收记录。 |
| `aou_events.csv`、`aou_messages.csv`、`aou_summary.json` | AXI over UCIe 消息、事件与汇总。 |
| `aou_check_summary.json`、`link_check_summary.json`、`check_summary.json`、`protocol_summary.json` | 汇总各项检查结果；整次运行是否通过，仍以最终的 `summary.json` 为准。 |
| `memsim_bridge.csv`、`memsim_bridge_summary.json`、`memsim_check.json` | 记录公共后端与存储模型之间的请求和响应，并保存相关检查结果。 |
| `memsim_commands.csv`、`memsim_core.json`、`memsim_stats.txt` | 记录存储命令、核心配置和状态，以及相关统计信息。 |
| `memsim_dfi.csv`、`memsim_dfi_signals.csv`、`memsim_image.csv`、`memsim_journeys.json` | 记录 DFI 交互、实际内存镜像和请求轨迹，可用于追踪数据流向。 |
| `memsim_view.html`、`memsim_data/` | 用于查看存储过程的网页及其配套数据。 |
| `trace_view.html`、`trace_flits_data/`、`trace_paths_data/`、`view_store.js` | 链路浏览页面及其分片数据；使用时需要保留配套目录。 |
| `wave_audit/` | 波形审计的中间结果与检查记录。 |

## 核对设备模型和程序

| 文件或目录 | 看什么 |
| --- | --- |
| `build/rtl.json` | `rtl` 记录 L0 开关、生效容量和两块 TCM 容量。`layout` 给出地址布局，`target` 和 `model` 标识所选 RTL。 |
| `build/model_parameters.h` | `KP_enableFetchL0` 为真时，`KP_fetchCacheBytes` 表示 L0 容量，单位为字节。`KP_itcmSizeKBytes` 和 `KP_dtcmSizeKBytes` 的单位为 KiB。 |
| `config/npu_model.json` | 设备实际采用的 `fetch_l0_enabled`、`fetch_l0_kib`、`itcm_kib`、`dtcm_kib` 以及 `itcm_latency_cycles`、`dtcm_latency_cycles`。 |
| `traces/npu_requests.csv` | NPU 外部请求与响应，含序号、原生 ID、AXI ID、数据和掩码。片上取指和数据读取不在此列。 |
| `build/program.elf` | 由启用 RVV 的 CoralNPU 加载的 RV32 程序。 |
| `build/program.dis` | ELF 反汇编，可核对 vsetvli、vle32、vfmul、vfadd、vse32 指令。 |
| `build/simulator.path` | 运行入口选中的 coralnpu_sim 路径。 |

以 500 MHz、ITCM 和 DTCM 各 512 KiB、L0 开启且容量为 4 KiB 的配置为例，`build/rtl.json` 的 `target` 为 `//native:i512-d512-l01-c4k.so`。头文件中的 `KP_fetchCacheBytes` 为 4096，`config/npu_model.json` 中的 `fetch_l0_kib` 为 4。ITCM 和 DTCM 的读延迟若分别设为 3 和 1 周期，运行时的两个延迟字段应分别为 3 和 1。

在这组配置下，输入 `"red "`、生成长度为 3 且开启 KV 缓存时，TinyLLM 的实测完成周期数为 222,187。内核仿真时间为 222,187 ÷ 500 = 444.374 μs。

## 这次运行重点看什么

先确认 input.json 中 prompt 保留了末尾空格、generated_tokens 和 kv_cache 符合本次选择。
再核对返回权重、KV、中间 trace、生成 token 和 forward 计数。
`llm_summary.json.execution` 记录 RVV FP32 线性层执行信息；默认运行完成 42 次线性层调用。
权重、KV、trace、token、report 的设备地址从 0x90000000 起分区，具体地址见对应的计算源码说明。
CoralNPU 的设备地址直接交给本项目 AXI 适配器；阅读 Vortex 的对照记录时，还需考虑其 BAR 映射。

```mermaid
flowchart LR
  A["这次运行的输入设置"] --> B["编译与运行日志"] --> C["计算完成记录"] --> D["返回数据 + 协议检查"] --> E["summary.json / report.md"]
```

## 读数字时先看三件事

1. **字段在哪个文件？** 同名 passed 在 completion 与 summary 中覆盖的范围不同。
2. **时间从哪里开始算？** `tick_fs` 是设备结束时的仿真时刻。计算内核耗时用 `completion.cycles` 除以 `npu.clock_mhz`，单位为 μs。
3. **数的是哪种请求？** 一笔对齐的 16 字节 NPU 原生外部请求对应一个 AXI burst。`axi.burst_beats` 决定这个 burst 有几个数据拍。

LLM 先读输入 token、生成 token、forward_calls、各阶段数值比较。
默认 `red ` 生成 `blu`；开关 KV 的对照应得到相同文本，
但也必须核对中间值和链路。token 一样不自动证明所有计算正确。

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
