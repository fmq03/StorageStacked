# llm_parallel.h：组内线程怎样共享中间结果

所属项目：Vortex。源码目录：[`vortex_StorageStacked/`](../../../../../../vortex_StorageStacked/)。
当前源码：[本地文件或目录](../../../../../../vortex_StorageStacked/user/llm/src/llm_parallel.h)。固定提交链接用于对照原讲解版本。

对应源码：[llm_parallel.h](https://github.com/hy2581/vortex_StorageStacked/blob/977cfe8acb737d2f99a6304135a861ba8112ca9c/user/llm/src/llm_parallel.h)。

`LlmScratch` 保存一个 GPU 工作组共享的中间数组和计数，默认占用 660 字节。主机通过 `launch.lmem_size = sizeof(LlmScratch)` 申请，设备通过 `__local_mem()` 取得地址。

这些中间数组使用 GPU 共享局部内存；权重、KV、trace、token 和 report 仍通过外部存储访问。分析线程协作时，应分别跟踪这两类数据。

| 内容 | 用途 |
|---|---|
| `x/n1/q/k/v/.../logits` | 一个 token 位置计算中的中间向量 |
| `probs` | 两个注意力头的概率 |
| `errors/calls/best/linear_calls` | 线程 0 更新的错误数、前向次数、选出的 token 和线性层次数 |
| `column_counts[tid]` | 每个线程独立累计实际计算的输出列数 |

线性层中，线程 t 计算 `t, t+blockDim.x, ...` 列，并写入共享输出数组。
所有线程执行工作组屏障后，线程 0 或下一线性层才能消费这些结果。
默认 8 个线程，线性层执行 42 次，实际列数为 `[60,54,54,54,54,54,54,54]`。
这些计数会写入 report，由 CPU 实际回读，再交给独立参考程序核对。
