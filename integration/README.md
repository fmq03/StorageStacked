# 共享存储集成

本工程把独立模型连接为存储系统，为独立 AXI、Vortex 和 CoralNPU 提供共享实现。归属和依赖规则见 [目录约定](../docs/layout.md)，激励与模块路径见 [运行地图](../docs/run-map.md)。

默认链路为 AXI256 → AXI2Flit → AoU/UCIe → C++ AouTarget → SimpleMem FIFO → 在线 mem_sim。有效读写和完成时间来自真实内存模型，响应沿原链路返回。

## 接口与构建

公开头位于 `include/storage_axi/`，接口为 `storage_axi::AouBackend`、AXI 信号/端口和 `StorageConfig`；详见 [接口契约](INTERFACE.md)。独立 SystemC 宿主通过 `add_subdirectory` 使用 `StorageStacked::axi`，gem5 通过 `scons/` 注册相同源码并使用自己的内核。

`storage_manifest.json` 是源码、include、组件来源、检查器和结果配置路径的唯一来源。Python 读取器在 `python/`，CMake 读取器在 `cmake/`。按选择的目标验证依赖，不要求无关候选模块存在。

可选 HIF 后端目标为 `StorageStacked::hif_memsim`，由 `cmake/hif_memsim.cmake` 定义；独立 HIF 测试直接消费它。默认 AXI 构建不启用 HIF 或 RTL Bridge。

```bash
# 在仓库根目录执行。只构建共享库；独立 JSON 应用另用 axi_StorageStacked/run.sh。
bash integration/run.sh build
bash integration/run.sh systemc-prefix
```

独立 SystemC 可用 `STORAGE_SYSTEMC_PREFIX`、`STORAGE_CXX_STANDARD` 选择兼容安装。宿主 CMake 可提供 `STORAGE_SYSTEMC_TARGET`。每进程仅一套内核、1 fs；gem5 不链接独立 Accellera 二进制。

## 联调入口

[交付的 AXI2Flit 和 Flit2HIF RTL](tests/rtl_delivery/README.md)复用 HIF 适配器，用 `bash integration/run.sh rtl memsim` 验证真实内存路径，用 `bash integration/run.sh rtl fl` 验证配套 HIF 行为模型。

```bash
# 参考内存协议联调，覆盖多位宽、资源平面、反压和错误记分板
bash integration/run.sh protocol preflight

# Bridge：RTL 本体、真实内存、C++/RTL 相同场景对拍
bash integration/run.sh bridge rtl-test
bash integration/run.sh bridge rtl-memsim-test
bash integration/run.sh bridge rtl-diff

# HIF 与真实 mem_sim；可选小型 SV 主机
bash integration/run.sh hif test
HIF2MC_VERILATOR_DEMO=ON bash integration/run.sh hif test

# 用已有 full 结果进行实际证据破坏，验证检查器会拒绝
bash integration/run.sh checkers <完整结果目录>
```

具体范围见 [Bridge 联调](tests/bridge_chain/README.md)、[HIF 联调](tests/hif_memsim/README.md)、[协议链路](docs/UCIe全链路仿真计划与使用.md)。构建产物分别在测试场景的 `build/`、`sim/`，或调用方指定的新目录中；均不纳入源码提交。

`src/adapters/` 拥有可复用连接；`tests/support/` 拥有参考端、BFM、记分板和 socket 测试设施。检查器和分析器在 `checks/`，检查器自身的负向测试在 `tests/checkers/`。

RTL Bridge 的原生接入候选位于 `src/adapters/ucie_bridge/`，当前未切换三个正式运行入口，详见 [待接入说明](docs/native-rtl.md)。Bridge 和 HIF 目前是分别接入 mem_sim 的两条路径。

## 维护

SystemC 源码和通用工程机制由 common 拥有，模型实现由 components 拥有；本工程不包含处理器 ELF、SDK 或平台私有类型。源码版本与来源保存在 `VERSION`、`config/sources.json`。负责人以仓库维护者及当前协作分工为准。
