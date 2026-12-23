# AXI 存储接口 v1

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/`](../../axi_StorageStacked/)。

公共存储模块通过 `storage_axi::AouBackend` 接收 AXI 请求并返回响应。端口在 `axi_signals.hh` 中声明为 SystemC `sc_in` 和 `sc_out`，既可直接绑定信号，也可通过 `Signals` 和 `MasterPorts` 连接。

接入时先核对端口方向和数据宽度，再检查握手、地址、ID 和突发约束。下文的信号方向均以存储端为参照。

| 通道 | 驱动 → 存储 | 存储 → 驱动 |
|---|---|---|
| AW | awaddr[63:0], awid[15:0], awlen[7:0], awsize[2:0], awburst[1:0], awvalid | awready |
| W | wdata[255:0], wstrb[31:0], wlast, wvalid | wready |
| B | bready | bid[15:0], bresp[1:0], bvalid |
| AR | araddr[63:0], arid[15:0], arlen[7:0], arsize[2:0], arburst[1:0], arvalid | arready |
| R | rready | rid[15:0], rdata[255:0], rresp[1:0], rlast, rvalid |

`clk` 上升沿采样 VALID 和 READY。VALID 遇到反压时必须保持为真，负载也必须保持不变。
WSTRB 的第 i 位选择 WDATA 中的第 i 个字节；窄拍根据绝对地址的低 5 位选择总线 lane。
AW/AR 的 burst 必须为 1（INCR），size ≤ 5，地址须按每拍大小对齐，burst 不得跨越 4 KiB 边界。
线上 ID 字段保留 16 位，AoU 的可传输范围为 1～1023。驱动负责分配和回收 ID，并确保仍在使用的 ID 不会重复分配。
写数据按 AW 顺序发送，WLAST/RLAST 须准确标记末拍。读写事务分别在 B/R 通道完成握手时结束。
未提供 AXI lock/cache/prot/user 外部扩展端口；资源平面按 ID 对 planes 取模选取。

调用方须在构造模块前设置全局 1 fs 时间分辨率；两个驱动的适配层分别负责保证时钟映射。
启动时保持 resetn=false 至少 3 个 AXI 周期，并等待 `ready()` 表示 UCIe 训练完成，
然后在非采样沿解除复位。运行中重新复位或取消在途事务不属于 v1 契约支持的范围。

`StorageConfig` 仅包含存储窗口、链路和内存参数，以及结果目录。
其中不包含设备时钟、ELF、TLM payload、CPU 或 gem5 SimObject。
`trace()` 用于注册 UCIe/AXI2Flit 内部波形，`Signals::trace()` 用于注册外部 AXI 信号波形。
`AxiMonitor` 可记录五通道握手与反压稳定性；两个驱动还保留各自的来源事务检查。
`finish(period, &stats)` 可选接收 `AxiMasterStats`，并将主端接收数、完成数、最大在途数、
容量拒绝数和排空状态写入协议摘要；原有的 `finish(period)` 调用方式仍然有效。
调用方必须等所有 B/R 事务完成后再执行 `finish(directory)`，否则不能判定运行已完成。

整个请求必须位于 `[base, base+size)` 内，否则返回 DECERR（3）。
不支持的协议结构在入口失败，不通过私有 RAM 或 functional 旁路完成。
有效读写调用在线 mem_sim；其完成时间决定 AXI 返回时机，反压可向前传播。

本项目提供源码级集成接口，不承诺兼容不同 SystemC 版本的二进制 ABI。
gem5 和独立 SystemC 必须分别编译 `storage_axi/*.cc`；二者可以分别链接各自的
`libstoragestacked_memsim.so`，该库自身不包含 SystemC。

## gem5 的编译配置

`storage_axi/SConscript` 注册公共存储与 `AxiMonitor` 实现。可选环境变量
`STORAGE_LINK_CONFIG` 指向一个包含 `lanes`、`rate_gtps`、`bits_per_symbol`、`tat_ns`
的 JSON 文件，`link_options.py` 验证后为相关源文件设置 UCIe 编译定义。
未设置时采用 `link_config.h` 中的默认值。该设置只决定当前驱动构建时使用的参数，不会修改公共头文件；
多个驱动可以使用各自独立的构建目录，选择不同的链路参数。
