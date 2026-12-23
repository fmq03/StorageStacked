# result 文件导读

> 以下目录结构用于原生运行。Docker 会导出到 `results/<运行编号>/coralnpu/<任务>/`，详见[离线使用说明](../离线交付/README.md)。本页引用的历史实验目录仅作示例，原始文件未随源码分发。

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../coralnpu_StorageStacked/)。

[返回文档目录](README.md)

CoralNPU 将每个项目的仿真结果保存在 `user/<项目>/result/` 下。一次运行对应一个目录，顶层的 `report.md` 给出实际模型、任务输出和执行时间，`summary.json` 保存可供脚本读取的验收结果。

## 1. 先找到一次运行

各项目的 `result/README.md` 列出场景名称、验收状态、L0 开关及 ITCM/DTCM 容量。比较不同 L0 容量或读延迟时，进入场景目录查看设备实际采用的参数。

单次运行保存在 `result/<运行编号>/`，批量实验通常使用 `result/<批次>/<场景>/`。例如，`llm/result/l0-size-sweep/l0-4k/` 是 4 KiB 取指 L0 的 TinyLLM 运行目录。同批次的 `sweep.json` 汇总了四种容量下的周期数、内核时间和输出。

模型名称中的 `i8-d32-l01` 表示 ITCM 8 KiB、DTCM 32 KiB、L0 开启且容量为 1 KiB。`l00` 表示关闭 L0，`l01-c4k` 表示开启 4 KiB L0。ITCM 和 DTCM 的读取周期在运行时设置，同一模型可以对应多组读延迟。

## 2. 每个场景的目录结构

```text
<一次运行>/
├── report.md                  人读报告
├── summary.json               最终状态和检查汇总
├── config/                    输入配置、模型回读和环境记录
├── logs/                      编译、仿真、校验日志
├── build/                     可执行程序与模型构建参数
├── traces/                    原始请求、波形和内存记录
├── checks/                    计算、协议、链路、内存和波形检查结果
└── views/                     可视化网页及配套资源
```

不同负载和失败阶段产生的文件数量不同。例如编译失败时可能还没有 `traces/` 或 `views/`。
运行器退出时将文件分到相应子目录，运行期间部分文件可能仍在场景目录的顶层。

## 3. 推荐阅读顺序

1. 打开 `report.md`，确认输入、输出、实际模型参数和验收结论。
2. 检查 `summary.json`，只有顶层 `passed` 为 `true` 才表示整次验收通过。
3. 对照 `config/input.json` 和 `config/npu_model.json`，检查配置与实际加载的模型是否一致。
4. 在 `checks/smoke_summary.json` 或 `checks/llm_summary.json` 中查看独立数值校验。
5. 需要分析访存时，再打开 `views/` 网页并对照 `traces/` 原始记录。

`checks/completion.json` 中的完成标志和 mailbox 说明设备执行结束；最终验收还要求
计算结果、AXI 五通道、VCD、Flit、在线内存返回数据全部通过。
只有编译成功、设备退出或网页存在，都不足以表示整次运行通过。

## 4. config：从配置文件核对实际模型

| 文件 | 内容及用途 |
|---|---|
| `input.json` | 运行入口校验并填入默认值后的配置快照，设备参数在 `npu` 中 |
| `resolved.json` | 传给仿真器的架构、负载和 ELF 配置，设备参数在 `architecture.npu` 中，`kernel` 路径相对运行目录解析 |
| `npu_model.json` | 实际加载的设备库及读端口回读结果，含 L0 开关和生效容量、两块 TCM 的容量与读取周期、RVV/浮点支持及地址布局 |
| `config.json` | 运行器使用的设备与 AXI 时钟周期、地址窗口、burst 拍数和反压等设置 |
| `ucie_config.json` | 实际 UCIe 参数 |
| `memsim_config.json` | 实际内存标准、通道、队列和时序设置 |
| `environment.json` | 存储依赖版本、程序和库的位置及文件大小 |

以 TinyLLM 的 4 KiB 场景为例，可逐项对照 `config/input.json`、`build/model_parameters.h` 和 `config/npu_model.json`。

| `input.json` 的 `npu` 字段 | 配置值 | 核对方法 |
|---|---:|---|
| `clock_mhz` | 500 | `config.json` 中的 `device_period_fs` 为 2,000,000 fs |
| `fetch_l0_enabled`、`fetch_l0_kib` | `true`、4 | `KP_enableFetchL0` 为 `true`，`KP_fetchCacheBytes` 为 4096 字节，设备回读容量为 4 KiB |
| `itcm_kib`、`dtcm_kib` | 512、512 | `npu_model.json` 中的同名字段均为 512 KiB |
| `itcm_latency_cycles`、`dtcm_latency_cycles` | 3、1 | `npu_model.json` 中的同名字段分别为 3 和 1 个 NPU 周期 |

关闭 L0 时，输入保留 `fetch_l0_kib` 的配置值，模型中的生效容量为 0 KiB。此时头文件中的容量常量不能单独用来判断缓存是否启用。查阅历史记录时，若设备快照未保存某个字段，应以该批次的构建参数和时序记录为准。

## 5. logs 与 build：构建或执行失败时看这里

| 文件 | 用途 |
|---|---|
| `logs/build.log` | 程序编译、RTL/设备库构建和运行器构建日志 |
| `logs/run.log` | 设备执行、异常、超时和结束信息 |
| `logs/validation.log` | 校验入口的输出 |
| `logs/verification.log` | 各底层检查器的详细输出 |
| `build/program.elf` | 实际执行的用户程序；TinyLLM 的独立参考模型快照随 ELF 保存 |
| `build/program.dis` | TinyLLM 反汇编，供检查实际 RVV 指令 |
| `build/model_parameters.h` | RTL 生成时使用的开关与容量参数，缓存容量按字节记录 |
| `build/rtl.json` | 所选 RTL 变体、地址布局、构建目标和产物记录 |
| `build/simulator.path` | 运行器的相对位置，由脚本维护 |

若 ELF 链接失败，先在 `logs/build.log` 中检查代码段和数据段是否超出 TCM 容量。若运行器报告 L0 容量或 TCM 布局不匹配，对照 `build/rtl.json` 中的 `rtl`、`target` 与 `config/resolved.json` 中的 `architecture.npu`。读延迟由运行器单独设置，核对时使用 `config/npu_model.json`。
`build/simulator.path` 和 `config/environment.json` 引用内部缓存。移动整个结果目录后，
报告及原始数据仍可阅读，但重新执行程序需要恢复或重建对应运行环境。

## 6. traces、checks 与 views：从结论追到证据

| 检查对象 | 原始记录（traces/） | 检查结果（checks/） |
|---|---|---|
| 外部请求与返回 | `npu_requests.csv`、`transactions.csv` | `smoke_summary.json`、`llm_summary.json`，以及顶层 summary.json |
| AXI 协议与实际波形 | `axi_events.csv`、`axi_wave.vcd` | `check_summary.json`、`protocol_summary.json`、`wave_audit/summary.json` |
| AXI 到 Flit 及链路 | `aou_events.csv`、`ucie_soc.csv`、`ucie_mem.csv`、`ucie_flits.csv`、`flit_pairs.csv` | `aou_check_summary.json`、`link_check_summary.json` |
| 在线内存 | `memsim_bridge.csv`、`memsim_commands.csv`、`memsim_dfi_signals.csv`、`memsim_image.csv` | `memsim_check.json`、`memsim_core.json`、`memsim_bridge_summary.json` |

SMOKE 的计算结果为加一后的输出字；默认输入 41 时输出 42。
TinyLLM 的 `checks/llm_summary.json` 包含生成文本、token、数值误差、KV 检查及阶段时间；
默认负载生成 `blu`。这些负载用于功能验收，不能代表完整大模型的精度评估。
burst 使用自定义输出字，需看顶层 summary.json 的 benchmark/检查结果。

内核仿真时间（μs）等于 `summary.json` 中的 `completion.cycles` 除以 `config/input.json` 中的 `npu.clock_mhz`。例如，4 KiB 场景用时 222,187 ÷ 500 = 444.374 μs。`checks/completion.json` 的 `tick_fs` 从 SystemC 仿真起点计时，包含设备开始执行前的时间。

`npu_requests.csv` 记录设备发往外部存储的事务，无法由此统计 L0 回填或 DTCM 读取次数。片上访问需要独立采样 ITCM 取指握手和 DTCM 读写握手。例如，`l0-4k` 的 238 次 ITCM 回填与 4,196 笔外部事务分别统计。

`views/trace_view.html` 查看 AXI/UCIe 路径，`views/memsim_view.html` 查看内存过程。
`views/axi_view.gtkw` 是 GTKWave 信号列表，引用 `traces/axi_wave.vcd`。
HTML 同目录下的 JS、SVG 和 `*_data/` 是网页资源；分享网页时应保留整个运行目录结构。

## 7. 运行并查看示例

完成原生构建后，在本项目的 `user/` 目录中执行。若已有同名输出目录，请换用新的目录名。

```bash
./run.sh smoke
./run.sh llm --output result/llm-example
run=llm/result/llm-example
cat "$run/report.md"
cat "$run/config/input.json" "$run/config/npu_model.json"
cat "$run/build/rtl.json" "$run/checks/completion.json"
```

[配置实验](05-配置实验与USER负载详解.md)介绍如何设置 4 KiB 的 L0 并记录另一次运行。

## 8. 结果整理是怎样接入运行器的

仿真器和共享存储检查器直接读写运行目录中的文件。校验及退出阶段由
[result_layout.py](../../coralnpu_StorageStacked/coralnpu/runtime/result_layout.py) 统一分类和修正展示链接，
[session.py](../../coralnpu_StorageStacked/coralnpu/runtime/session.py) 更新项目的结果索引。
对分类后的结果重新校验时，检查入口会临时恢复原接口，结束后再次整理。

各批次的配置、计时范围和检查结果见[验证说明](08-验证说明.md)。
