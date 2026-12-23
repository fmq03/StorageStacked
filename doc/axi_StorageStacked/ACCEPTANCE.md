# 独立 AXI 存储验收

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/`](../../axi_StorageStacked/)。

AXI 独立验收会检查计算输入、协议行为、链路数据和在线内存结果。先在 `axi_StorageStacked/` 中准备环境并完成构建，再执行测试；每次运行都使用新的结果目录。

## 1. 运行入口

```bash
./run.sh setup
./run.sh build
./run.sh test
```

入口自动生成 `results/acceptance-<时间>/`；也可用 `--output results/自定义新目录`。总摘要 `summary.json` 与所有场景均须为 `passed: true`。

## 2. 检查范围

完整验收覆盖以下内容：

- 19 项原生内存测试，以及在线 C ABI 的字节掩码、队列和大地址窗口测试。
- SMOKE、default、slow、backpressure、replay、decode_error、read_only、write_only 八个场景。
- 沿真实 AXI → AXI2Flit → 双向 UCIe → 在线内存链路逐字节回读，并核对 VCD/CSV、Flit、内存子请求、DRAM/DFI 和最终镜像。
- B/R 反压、重放、窄拍与部分写入、ID 重用、4 KiB 页末访问，以及合法窗口外请求的 DECERR。
- 将内存周期放大四倍后，相同首笔写操作的往返延迟会增加。后续请求可能落入不同刷新窗口，因此不要求整个序列的耗时单调递增。
- 拒绝六类非法输入和被篡改的读返回；退出码和文件存在与否不能代替对校验结果的检查。

## 3. SMOKE 与新增用例

单独执行 `./run.sh smoke` 时，`summary.json.passed`、`summary.json.smoke_passed` 和 `smoke_summary.json.passed` 必须同时为 true。输入与输出格式见 [INPUTS.md](INPUTS.md) 和 [OUTPUTS.md](OUTPUTS.md)。

新增测试可参考 [SMOKE 教程](03-从零添加SMOKE测试.md) 和 `examples/edge_cases.json`。边界示例不自动计入上述八场景验收。

## 4. 结果解释与模型范围

模型范围和 AXI 子集见 [README.md](项目说明.md) 和 [INTERFACE.md](INTERFACE.md)。PHY/DFI 为行为模型；验收覆盖当前仿真功能及其时序反馈。

历史验证的关键数值和方法汇总在 [输出与验证说明](OUTPUTS.md) 中，历史结果目录已移出项目树。当前结论以本次新生成的结果为准。
