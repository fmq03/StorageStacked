# 统一系统中的链路接入

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/axi2flit/`](../../../../../axi_StorageStacked/axi2flit/)。

AXI2Flit、UCIe 和 mem_sim 均作为公共存储项目的普通源码目录维护，计算平台的请求驱动由各自项目提供。AoU 支持和观察接口已纳入 `ucie-model` 源码，使用时无需另装补丁。

| 文件 | 职责 |
|---|---|
| ucie_aou_adapter.h | 在 Flit 握手接口与 UCIe FDI FIFO 之间进行双向适配 |
| aou_target.h | 存储请求解包、后端提交及响应打包 |
| simple_burst_memory.h | 独立链路测试使用的内存 |
| [aou_format6.h](../../../../../axi_StorageStacked/protocol/include/aou_format6.h) | 共享帧映射；文件实际位于项目根目录下的 protocol/include |
| ../include/simple_mem_if.h | 存储请求与响应类型 |

统一在线入口为系统根目录 `./run.sh run`，验收入口为 `./run.sh test`。
文件输入或外部处理器提供的 AXI master 可经本链路和 MemSimBackend 访问在线 mem_sim。
调用方使用同一套 SystemC，时间分辨率为 1 fs；对外接口见 [INTERFACE.md](../../../INTERFACE.md)。

AXI2Flit 仍保留独立的 SystemC 测试入口，但需另行准备独立的 SystemC 测试环境：

```bash
make -C axi2flit/systemc reference-check
make -C axi2flit/systemc preflight
make -C axi2flit/systemc full-link-all
make -C axi2flit/systemc ucie-unit
```

默认 `UCIE_DIR=../../ucie-model`（相对于 `systemc/` 目录），公共协议头文件位于 `../../protocol/include/`。
`reference-check` 只检查依赖文件是否存在；模型接口通过编译和回归验证，不再依赖 `git apply`。

```text
Axi2Flit ⇄ UcieAouAdapter ⇄ 双向UcieLink ⇄ AouTarget ⇄ Memory
```

Adapter 将 sc_signal 握手信号与四个 sc_fifo<FdiFlit> 端口相连。Target 与内存通过
SimpleMemRequest/Response FIFO 连接。训练完成后解除复位，存储响应沿原链路返回。
详细接口见 `../doc/wire_contract.md` 和 `../doc/design.md`。
交接时建议复制整个系统及所需结果目录，无需单独克隆，也无需给内部模块打补丁。
