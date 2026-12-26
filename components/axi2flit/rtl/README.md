# 转接桥 RTL

以下两端均来自 `axi2flit_delivery_20261210.tar.gz`。在仓库根目录执行独立测试，需要 Verilator 5 和支持 C++20 的编译器。每次仅实例化被测顶层及共享的 AoU 传输模块。

```bash
source common/toolchain/env.sh
make -C components/axi2flit CXX="$CXX" rtl-axi2flit
make -C components/axi2flit CXX="$CXX" rtl-flit2hif
```

第一项核对 32 字节掩码写、读响应、反压和未对齐读写的本地 SLVERR。第二项驱动 HIF 引脚，核对 64 字节掩码读回、写指针、读 token、WRESP 和两拍 RDATA。可用 `BUILD` 指定构建目录。接入 UCIe 和真实内存请使用[集成测试](../../../integration/tests/rtl_delivery/README.md)。

## 两个顶层

- `axi2flit_soc`：SoC 侧，AXI4 从机 ⇄ 250B Flit（接 D2D Adapter 的 FDI）。
- `flit2hif_target`：存储侧，250B Flit ⇄ MC 的 HIF 主机接口（接存储控制器 MC）。

例化层次：

```
axi2flit_soc
└── aou_transport ── aou_flit_tx、aou_flit_rx、aou_sync_fifo / aou_chunk_fifo（接收缓冲）
flit2hif_target
└── aou_target_core ── aou_transport（同上）、aou_sync_fifo（响应发送队列）
aou_pkg：协议常量、消息格式与编解码函数，各模块 import
```

编译顺序：`aou_pkg.sv` → `aou_sync_fifo.sv`、`aou_chunk_fifo.sv`、`aou_flit_tx.sv`、`aou_flit_rx.sv` →
`aou_transport.sv` → `aou_target_core.sv` → `axi2flit_soc.sv`、`flit2hif_target.sv`。文件表维护在 [sources.mk](sources.mk)。

约定：可配置项（数据位宽、RP 数、各级深度、HIF 控制器配置等）是模块 `parameter`；AoU 线上格式固定的量是
`aou_pkg` 的 `localparam`，两端必须一致。参数越界的 `$fatal` 只用于仿真，综合时定义 `SYNTHESIS`。

设计说明见 [设计文档](docs/设计文档/)。仿真模型（HIF 控制器模型、满速 MC 模型）在[联调目录](../../../integration/tests/rtl_delivery/model/)，不属于交付 RTL。

两个顶层均输出 `protocol_error` 和 6 位 `protocol_error_code`。原因码见 `aou_pkg::fault_reason_t`。低 4 位为原因，高 2 位为 RP 编号，共享故障的高 2 位取 0。

| protocol_error | protocol_error_code | 行为 |
|---|---|---|
| 0 | 0 | 正常运行 |
| 0 | 非零 | SoC 侧隔离一个空闲 RP。读、写无主响应的原因分别为 4、5。其他 RP 可继续接受请求 |
| 1 | 非零 | 本端停机。已给出的 AXI R/B 响应拍和 HIF 命令或写数据拍保持至握手 |

复位清除故障记录和 RP 隔离状态。
