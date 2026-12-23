# LLM：运行后到哪里看结果

所属项目：Vortex。源码目录：[`vortex_StorageStacked/`](../../../../../../vortex_StorageStacked/)。
当前源码：[本地文件或目录](../../../../../../vortex_StorageStacked/user/llm)。固定提交链接用于对照原讲解版本。

本页介绍 Vortex TinyLLM 结果的查看方法。先找到本次运行，检查总报告、输入配置和任务摘要，再按需追踪日志、事务和波形。文件是否齐全取决于运行到哪个阶段。

以下路径默认相对于某一次运行目录；构建和测试入口可能再增加批次或场景子目录。

## 打开自己这次的结果

假设刚从原项目 user 目录运行：

```bash
./run.sh llm --output result/reading-01
cat llm/result/reading-01/input.json
cat llm/result/reading-01/report.md
cat llm/result/reading-01/summary.json
```

先查看 `input.json`，确认本次实际使用的设置。`report.md` 便于阅读，
`summary.json` 则给出最终结论。运行失败时，文件可能尚未生成齐，先看失败阶段再决定打开哪个日志。

## 先看这几个文件

1. 打开 report.md 看运行结论和输出位置。
2. 检查 summary.json 的完整状态，再看 completion.json 的设备退出原因。
3. 查看 llm_summary.json 的生成 token、模型数值比较和 KV/中间结果检查。
4. 需要追踪访存时，从 transactions.csv 查看地址，再关联 AXI、UCIe 与 MEMSIM 记录。

即使程序退出码是 0，或 `completion.json` 显示设备已结束，也要等 `summary.json` 的完整检查结果。

## 每次运行常见的文件

| 文件或目录 | 看什么 |
| --- | --- |
| `llm_summary.json` | 实际生成 token、模型输入、独立数值核对与 SIMT 各线程工作量。 |
| `input.json` | 运行时保存的输入配置；先看它，确认自己没有打开旧结果。 |
| `resolved.json` | 运行所需的 architecture、程序路径、模型信息等解析结果。 |
| `environment.json` | 本次运行使用的环境与工具信息。 |
| `build/` | 用户程序、生成头文件及运行器选择记录；具体文件由平台编译流程决定。 |
| `build.log` | 平台检查、用户编译及解析阶段日志；编译失败先看这里。 |
| `run.log` | 设备/主机程序输出、仿真器信息和异常；运行失败先看这里。 |
| `validation.log`、`verification.log` | 结果与链路校验过程日志；数值或协议失败时查看。 |
| `completion.json` | 设备何时结束、为什么结束；这还不是整次运行的最终结论。 |
| `summary.json`、`report.md` | `summary.json` 给出最终检查状态，`report.md` 方便人阅读。 |
| `config.json`、`ucie_config.json`、`memsim_config.json` | 仿真器、编译链路、存储模型的实际配置记录；与 `input.json` 对照，确认参数实际用了什么。 |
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

## GEM5 + Vortex 的补充文件

| 文件或目录 | 看什么 |
| --- | --- |
| `build/host.elf` | GEM5 x86 CPU 执行的主机程序。 |
| `build/program.dis` | 本次设备 ELF 的反汇编，便于核对线程与屏障指令。 |
| `build/program.elf`、`build/program.vxbin` | RV32 ELF 与 Vortex 加载镜像。 |
| `build/programs.json`、`build/sources/`、`build/readback.json` | CPU/GPU 程序及源文件对应关系、本次编译保存的源码副本和实际读回的地址范围。 |
| `build/simulator.path`、`build/system.path` | 本次 GEM5 程序和 system.py 入口位置。 |
| `host_summary.json`、`soc_summary.json` | CPU 多线程工作、核活动和 SoC 配置/运行汇总。 |
| `mmu_translations.csv` | 地址转换观测记录。 |
| `stats.txt`、`hettrace/` | GEM5 统计及主机/设备访存追踪。 |
| `config.ini`、`config.dot` 及其图形文件、`citations.bib` | GEM5 自动导出的对象配置、连接图和引用信息。 |

## 这次运行重点看什么

先确认 input.json 中 prompt 保留了末尾空格、generated_tokens 和 kv_cache 符合本次选择。
再核对返回权重、KV、中间 trace、生成 token 和 forward 计数。
权重、KV、trace、token、report 的设备地址从 0x90000000 起分区，具体地址见对应的计算源码说明。
GPU 版本的设备地址还会经过 BAR 映射，关联 AXI 地址时要使用转换后的地址。

```mermaid
flowchart LR
  A["这次运行的输入设置"] --> B["编译与运行日志"] --> C["计算完成记录"] --> D["返回数据 + 协议检查"] --> E["summary.json / report.md"]
```

## 读数字时先看三件事

1. **字段在哪个文件？** 同名 passed 在 completion 与 summary 中覆盖的范围不同。
2. **单位是什么？** tick_fs 是 fs，周期数要配合该设备的频率。
3. **数的是哪种请求？** 程序提出的一笔读写，可能拆成多个 AXI burst，再变成多个 UCIe flit 和内存请求。

LLM 先读输入 token、生成 token、forward_calls、各阶段数值比较。
默认 `red ` 生成 `blu`；开关 KV 的对照应得到相同文本，
但也必须核对中间值和链路。token 一样不自动证明所有计算正确。

## 怎样追查一笔读写

Vortex 从 transactions.csv 的地址、ID、开始/完成时间和 segments 开始。
一笔 TLM 请求可能有多个 AXI burst；用各笔 segments 的总和对照 AXI 地址握手数。

再去 axi_events.csv 找对应地址通道与 R/B 返回，
需要看停顿时，打开同一时间区间的 axi_wave.vcd。
用 UCIe 与 mem_sim 的关联记录继续向后追，不要仅用两份 CSV 的行号相等来配对。

请求 ID 可能在完成后再次使用。追查时要同时看读写方向、发生时间和原请求序号。
如果数据分别以字节串、十进制总线值或浮点数显示，应先统一地址和字节顺序，再进行比较。

## 文件不全时先查哪里

| 最后完成的阶段 | 可能已有 | 下一步 |
|---|---|---|
| 本次保存的配置 | input.json、初始报告 | 看终端和 build.log |
| 编译 | build 中的程序 | 看运行阶段是否启动、run.log 是否报错 |
| 设备结束 | completion 和原始日志 | 等待或排查独立校验 |
| 完整校验 | summary、任务摘要与报告 | 检查最终 passed 及各项检查 |

可视化网页依赖同目录下的数据分片和 JS；复制分享时保留它们的相对位置。
结果里出现的历史计数、延迟属于那一份配置和程序，不能直接套到另一份实验。

本页是结果读法，不是本轮新仿真的通过报告。

`llm_summary.json.execution` 保存实际线程数、warp 数、线性层调用数和各线程完成的输出列数。默认 8 个线程完成 42 次并行线性层调用，使用一个工作组、一个 GPU 核。
