# HIF → mem_sim 独立集成

本目录拥有 HIF 与真实 `mem_sim::MemorySystem` 的联合测试和示例。可复用后端位于 `integration/src/adapters/hif_memsim/`，公开头位于 `integration/include/hif2mc/`，构建目标由 `integration/cmake/hif_memsim.cmake` 提供；[通用组件](../../../components/hif2mc/README.md)不依赖内存模型。

## 环境与入口

需要支持 C++20 的编译器、CMake 3.20 以上、Python 3 和构建工具。使用 Ninja 的脚本入口需要 Ninja；可选 RTL 示例需要 Verilator。此集成不依赖 SystemC，也不要求安装完整 Miniconda。

使用仓库固定工具链：

```bash
bash integration/run.sh hif test
bash integration/run.sh hif run
HIF2MC_VERILATOR_DEMO=ON bash integration/run.sh hif test
```

自备环境可直接配置 CMake，不运行环境脚本：

```bash
cmake -S integration/tests/hif_memsim -B .cache/hif-memsim \
  -DCMAKE_CXX_COMPILER=/path/to/c++ -DHIF2MC_VERILATOR_DEMO=ON
cmake --build .cache/hif-memsim --parallel 4
ctest --test-dir .cache/hif-memsim -R '^hif2mc_' --output-on-failure
```

源码路径通过 `storage_manifest.json` 读取。`MEM_SIM_DIR` 可显式替换真实后端源码，`STORAGE_STACK_ROOT` 可选择公共存储工程。`HIF2MC_BUILD_DIR` 可改变脚本构建目录，示例的 CSV/VCD 路径由调用方传入。切换编译器后使用新构建目录。

## 数据与语义检查

默认运行协议契约、真实后端和 C++ 回读示例，共 3 项 CTest；启用 RTL 示例后为 4 项。

- 通用协议检查 9 个场景；真实后端检查 Direct、Behavioral PHY 和双 stack 三种配置。
- 比较完整读回字节、mask 更新、RMW、53bit token、反压、路由及 PHY 完成统计。
- C++ 回读示例成功时输出 `HIF2MC ROUNDTRIP PASS`。
- `HifDemoMaster.sv` 是独立、自检查的 HIF 信号流量源；成功时输出 `HIF2MC VERILATOR PASS`。

credit 默认根据公共 controller command trace 观察 MC 发射；没有实际发射事件的合并/转发请求可按完成事件回退。这不表示 DFI 引脚已经消费命令，保留历史 trace 也有长期运行内存开销。

## 接入范围

示例没有连接现有 Bridge 或 CPU/GPU/NPU 原生链路。现有 Bridge 的 `mc_req/mc_rsp` 与这里的 HIF 端口不同，后续需要明确包装层和时间调度。当前通过仅证明声明契约及已执行场景，不代表厂商 HIF 合规或完整系统性能。

接口参数见[组件契约](../../../components/hif2mc/docs/interface_contract.md)，早期资料与原分支记录见[来源与验证](docs/sources_and_validation.md)。
