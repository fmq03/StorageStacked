# CoralNPU 文档入口

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../coralnpu_StorageStacked/)。

先运行 SMOKE，确认输入 41 能读回 42。再用 TinyLLM 固定输入 `"red "` 和生成长度，比较不同取指缓存容量、指令与数据读取延迟下的执行周期。

| 顺序 | 文档 | 读完能做什么 |
|---|---|---|
| 1 | [环境配置](01-用户环境配置说明.md) | 准备平台，找到实际输入和结果目录 |
| 2 | [配置实验与用户负载](05-配置实验与USER负载详解.md) | 分别调整 L0 容量、TCM 读取周期、外部存储参数和 KV cache |
| 3 | [从零添加 SMOKE](02-用户从0开始添加SMOKE简要指南.md) | 创建自己的任务目录、配置和源码 |
| 4 | [LLM 说明](03-LLM简要说明.md) | 看懂短文本输入、生成过程和检查结果 |
| 5 | [integration 说明](04-integration介绍.md) | 跟踪一笔计算请求怎样变成 AXI 访问 |
| 6 | [result 文件导读](06-result文件导读.md) | 在分类目录中找到配置、日志、波形、检查和可视化 |
| 7 | [阶段一与阶段二的参数配置及仿真结果](07-项目更新说明.md) | 对照 CPU、GPU 和 NPU 的默认值与实验值，解释同一任务的耗时差异 |
| 8 | [验证说明](08-验证说明.md) | 按任务和配置查找输出、执行周期、检查结果与原始报告 |

## 命令在哪执行

- 仓库根目录：`./build.sh --storage ../axi_StorageStacked --jobs 4`。
- 仓库的 `user/`：`./run.sh smoke` 或 `./run.sh llm`。
- 也可以从根目录执行 `./user/run.sh smoke`；配置和输出仍相对于所选任务目录。

例：`./run.sh smoke --config experiment.json --output result/trial-01`
读取 `user/smoke/experiment.json`，写入 `user/smoke/result/trial-01/`。
新结果目录必须尚不存在。

## 报告先看什么

1. 从 `report.md` 查看输入和输出，在 `summary.json` 中确认 `passed` 为 `true`。`checks/completion.json` 记录设备结束原因和 mailbox 状态，`checks/smoke_summary.json` 或 `checks/llm_summary.json` 记录任务校验结果。
2. 将 `config/input.json` 中的 `npu` 与 `config/npu_model.json` 对照，确认生效的 L0 容量、ITCM 和 DTCM 的容量与读取周期。
3. 用 `summary.json` 中的 `completion.cycles` 除以 `npu.clock_mhz`，得到内核仿真时间（μs）。例如，500 MHz 下执行 222,187 个周期，耗时 444.374 μs。
