# Bridge RTL

本组件实现 UCIe/AoU FDI 消息与内存事务接口 `mc_req/mc_rsp` 之间的 RTL 转换。源码、独立定向测试和结构说明在本目录；不依赖 mem_sim、SystemC 或处理器平台。

## 环境和验证

需要 Make、Verilator 和兼容其生成代码的 C++ 编译器。仓库私有 GCC 13.4 与 Verilator 5.048 已用于本轮验证；可自行提供兼容环境。

```bash
source common/toolchain/env.sh
make -C components/bridge CXX="$CXX" rtl-lint
make -C components/bridge CXX="$CXX" rtl-test
```

`BUILD` 可指定构建输出目录。入口自动创建目录，并向 Verilator 的子构建同时传递 CXX 和 LINK。`rtl-model-src`、`rtl-model-lib` 可生成供调用方使用的 C++ 模型。

## 接口和集成

- [RTL 接口和模块](rtl/README.md)、[内部结构](docs/RTL_STRUCTURE.md)。
- [跨组件联仿](../../axi_StorageStacked/integration/bridge/README.md)负责 SystemC、mem_sim、AXI2Flit/UCIe 的接线和测试。
- HIF 适配器的接口与本组件当前 `mc_req/mc_rsp` 接口不同，后续连接需要明确包装层。

组件来自 gmx 的 Bridge 实现。维护由对应模块维护者确认；原分支文档中的历史平台测试记录不代表当前平台已接入该 RTL。
