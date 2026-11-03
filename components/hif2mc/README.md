# HIF 按周期适配器

本组件提供 C++20 的 HIF 握手、pointer、LPR/HPR/WR credit、读响应配对、RMW 和逐拍数据行为。它通过抽象 `Backend` 接口提交事务，不依赖 SystemC 或 mem_sim，也不实现 DRAM 调度。

## 环境与独立构建

需要支持所用 C++20 特性的编译器，以及 CMake 3.20 以上和构建工具。可以使用自备 GCC/Clang；仓库私有 GCC 13.4 是已验证环境。无需 Conda、SystemC、Verilator 或内存后端即可编译本组件及其协议测试。

```bash
cmake -S components/hif2mc -B .cache/hif2mc -DCMAKE_CXX_COMPILER=/path/to/c++
cmake --build .cache/hif2mc --parallel 4
ctest --test-dir .cache/hif2mc --output-on-failure
```

固定工具链可先 `source common/toolchain/env.sh`，再把编译器参数设为 `"$CXX"`。测试使用独立时序内存后端，检查 9 个场景，包括反压、重试、RMW、错误和复位。`HIF2MC_SANITIZE=ON` 可启用调用方编译器提供的 ASan/UBSan。

## 接口

- `include/hif2mc/adapter.hpp`：`evaluate()` 只做组合求值；每个上升沿调用一次 `tick()`。
- `include/hif2mc/backend.hpp`：请求、发射/完成事件与后端时间推进的抽象边界。
- `include/hif2mc/hif_signals.hpp`、`verilator_binding.hpp`：信号快照和逐端口连接。
- [接口契约](docs/interface_contract.md)：位宽、延迟、资源、错误和不支持的控制。

`Config{}` 故意不能直接运行。调用方应提供显式参数，或选择 `Config::reference_64b()`；参考配置属于项目契约，未认证为厂商全部配置。

## 连接真实内存

[HIF→mem_sim 集成](../../axi_StorageStacked/integration/hif_memsim/README.md)提供具体后端、真实数据检查与可选 Verilator HIF 主机示例。该接线与测试归集成层；通用适配器保持独立。

维护由对应模块维护者确认。来源和原分支记录见[来源与验证](../../axi_StorageStacked/integration/hif_memsim/docs/sources_and_validation.md)。
