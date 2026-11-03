# 待接入的公共链路 transactor

`integration/src/adapters/ucie_bridge/rtl_aou_target.{cc,hh}` 保留自 gmx 的 `gem5_axi/`。它把 Verilated Bridge 的 MC 请求/响应转换为公共 SimpleMem FIFO 接口，本身不属于 gem5 第三方源码。

该候选实现尚未加入默认 source 目标。当前公共 `AouBackend::Fabric` 继续使用原 `AouTarget`；未来需另行处理目标选择、Verilator 模型构建、宿主时间调度及 AXI/Vortex/CoralNPU 端到端验收。保留此源码不代表当前原生处理器已使用 RTL Bridge。
