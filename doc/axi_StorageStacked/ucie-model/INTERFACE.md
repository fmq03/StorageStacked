# UcieLink SystemC 事务级接口说明

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/ucie-model/`](../../../axi_StorageStacked/ucie-model/)。

## 1. 模块边界

`UcieLink` 定义在 `src/ucie_link.h`，提供可独立实例化的双向 UCIe 行为链路。接入时，应先确认两端的收发方向，再配置 FIFO、流控和状态观察。下图展示两条业务方向：

```text
soc_tx_in  -> FWD TxAdapter -> FWD PHY -> FWD RxAdapter -> mem_rx_out
mem_tx_in  -> REV TxAdapter -> REV PHY -> REV RxAdapter -> soc_rx_out
```

正向和反向链路分别维护序号、Retry Buffer、ACK/NAK、信道随机流和 CDR 状态。
`Frame`、CRC、replay 标志和反馈消息均由模块内部处理，不经过公开端口。

## 2. 公开端口

以下端口方向均以 `UcieLink` 为参照：

| 端口 | SystemC 类型 | 方向 | 含义 |
| --- | --- | --- | --- |
| `soc_tx_in` | `sc_fifo_in<FdiFlit>` | 输入 | SoC 侧发往存储侧的事务 |
| `mem_rx_out` | `sc_fifo_out<FdiFlit>` | 输出 | 存储侧收到的事务 |
| `mem_tx_in` | `sc_fifo_in<FdiFlit>` | 输入 | 存储侧发往 SoC 侧的返回事务 |
| `soc_rx_out` | `sc_fifo_out<FdiFlit>` | 输出 | SoC 侧收到的返回事务 |
| `link_state` | `sc_out<unsigned>` | 输出 | `LinkState` 数值编码 |

四个数据端口统一使用 `FdiFlit`，因此不会出现 TX 使用 `FdiFlit`、RX 使用内部 `Frame` 的情况。

## 3. FdiFlit 定义

定义位于 `src/ucie_fdi.h`：

```cpp
struct FdiFlit {
    std::vector<std::uint8_t> payload;
    std::size_t valid_bytes;
    std::uint64_t transaction_id;
    std::uint8_t vc;
    BusinessKind kind;              // Request / Response
    sc_core::sc_time transaction_start;
    sc_core::sc_time fdi_time;
};
```

字段约束：

- `payload.size()` 必须等于当前格式规定的固定 Payload 容量：Standard256 为 236 B，Compact68 为 64 B；
- `valid_bytes <= payload.size()`，短事务的其余字节补零；
- `transaction_id`、`vc`、`kind` 和时间戳属于事务级仿真元数据；
- 只有 `payload` 会被封装进 `Frame.bytes`，并经过 PAM4/NRZ 调制和信道损伤；
- RX 完成 CRC 和序号检查，并在必要时完成重传后，去除链路 Header/CRC，再输出 `FdiFlit`。

## 4. 背压和流控

公开接口使用有界 `sc_fifo<FdiFlit>`。FIFO 满时，`write()` 会阻塞，或者 producer 等待
`data_read_event()`；这相当于事务级 ready/valid 背压。默认情况下，SoC TX 和 Memory TX 的 FIFO 深度由
`fdi_queue_size=64` 配置。链路内部 Retry Buffer 默认 64 Flit、最大 127 Flit；缓存满时 TX 停止
读取对应输入 FIFO，背压逐级返回上游。

`fdi_backpressure_events` 统计测试源因公开 FIFO 满而暂停的次数；
`retry_buffer_full_events` 和 `max_retry_buffer_occupancy` 描述链路可靠性缓存的压力。

## 5. 链路状态

`link_state` 输出以下 `LinkState` 数值：

| 数值 | 状态 | 定义 |
| ---: | --- | --- |
| 0 | `Reset` | SystemC 初始 delta-cycle 状态 |
| 1 | `Training` | 初始 `train_ui` 训练窗口 |
| 2 | `Active` | 训练完成，可以正常传输 |
| 3 | `Degraded` | 任一方向检测到 CDR 失锁或 deskew 失败 |
| 4 | `Failed` | Watchdog 超时，业务尚未完成 |

状态输出使用 `unsigned`，以兼容标准 SystemC trace；状态含义由 `LinkState` 枚举唯一规定。

## 6. 实例化示例

```cpp
sc_core::sc_fifo<FdiFlit> soc_tx(64), soc_rx(16);
sc_core::sc_fifo<FdiFlit> mem_tx(64), mem_rx(16);
sc_core::sc_signal<unsigned> state;

Stats stats;
Config cfg;
sc_core::sc_time ui(cfg.ui_fs(), sc_core::SC_FS);
UcieLink link("ucie_link", cfg, &stats, ui);

link.soc_tx_in(soc_tx);
link.soc_rx_out(soc_rx);
link.mem_tx_in(mem_tx);
link.mem_rx_out(mem_rx);
link.link_state(state);
```

本接口用于链路性能验证，属于事务级 FDI 接口，并非 UCIe 规范中的逐信号 `lp_data/pl_data/irdy/trdy`
接口。后续如需对接 RTL，需另加信号级 transactor，但无需改变此处的链路内部模型。
