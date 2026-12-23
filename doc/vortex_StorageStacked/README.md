# Vortex 文档入口

所属项目：Vortex。源码目录：[`vortex_StorageStacked/`](../../vortex_StorageStacked/)。

建议先完成环境配置并运行默认 SMOKE，熟悉结果目录和通过条件；再修改一项输入，观察配置对实际执行的影响。需要理解 CPU/GPU 分工、AXI 请求或研究指标时，再阅读相应专题。

| 顺序 | 文档 | 读完能做什么 |
|---|---|---|
| 1 | [环境配置](01-用户环境配置说明.md) | 准备平台，找到实际输入和结果目录 |
| 2 | [改配置、运行程序和看结果](06-配置实验与USER负载详解.md) | 改输入、比较慢内存和 KV cache，按出错阶段查原因 |
| 3 | [从零添加 SMOKE](02-用户从0开始添加SMOKE简要指南.md) | 创建自己的任务目录、配置和源码 |
| 4 | [LLM 说明](03-LLM简要说明.md) | 看懂短文本输入、生成过程和检查结果 |
| 5 | [integration 说明](04-integration介绍.md) | 跟踪一笔计算请求怎样变成 AXI 访问 |
| 6 | [验证说明](07-验证说明.md) | 查看主机 ISA、CPU/GPU 缓存、SIMT 和完整回归的结果 |

## 命令在哪执行

- 仓库根目录：`./build.sh --storage ../axi_StorageStacked --jobs 4`。
- 仓库的 `user/`：`./run.sh smoke` 或 `./run.sh llm`。
- 也可以从根目录执行 `./user/run.sh smoke`；配置和输出仍相对于所选任务目录。

例：`./run.sh smoke --config experiment.json --output result/trial-01`
读取 `user/smoke/experiment.json`，写入 `user/smoke/result/trial-01/`。
新结果目录必须尚不存在。

## 报告先看什么

先看 `report.md` 和 `summary.json`，再看 `smoke_summary.json` 或 `llm_summary.json`。
Vortex 还会生成 `host_summary.json`，用于检查模拟 CPU 的执行情况和线程分工。
CoralNPU 的 `completion.json` 保存设备结束原因和 mailbox 状态。
最终 `summary.json.passed=true` 表示整次检查通过；仅编译成功或设备结束还不够。

本文档依据工作区源码编写。预期输出仅供操作时参考；
历史结果和本次运行结果应分别查看，文档说明不能代替仿真验收。

研究对应关系与证据读法另见 [SoC 仿真模型分析](05-研究成果一分析.md)。
