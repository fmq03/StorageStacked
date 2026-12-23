# UCIe 全链路仿真使用说明

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/axi2flit/`](../../../axi_StorageStacked/axi2flit/)。

本篇介绍 AXI2Flit 各组件的联合测试流程：BFM 产生 AXI 请求，经桥和双向 UCIe 链路送至简单字节存储，再检查返回的状态和数据。
测试入口为 `systemc/tb/tb_full_link.cpp`，架构见[设计说明](systemc/design.md)。阅读时应先了解测试拓扑，再选择用例、运行测试并查看波形。

本文介绍的命令和产物对应 BFM 与简单内存组件测试。接口分别见[SoC 侧接口表](SoC侧接口对接表.md)和[存储侧接口表](存储侧接口对接表.md)。项目生产链路由 CoralNPU RTL 驱动在线 mem_sim；实际适配、时间同步与验收方法见[全链路联合仿真接入指南](全链路联合仿真接入指南.md)。

## 拓扑

```text
AXI BFM ⇄ Axi2Flit ⇄ UcieAouAdapter ⇄ UcieLink ⇄ AouTarget ⇄ SimpleBurstMemory
         AXI信号      Flit握手          FdiFlit FIFO          请求/响应FIFO
```

Target 直接连接 UCIe 的 mem_rx/mem_tx FIFO，无需额外的信号转 FIFO 适配器。
请求写入 FIFO 成功，仅表示内存已接受该请求并将其排队；请求实际执行后才会产生对应的 B 响应。
AXI 读写请求之间没有隐含的全局顺序；需要保证写后读依赖的测试，必须先等待 B 响应。

## 容量设计

每个 RP 能同时组装多少笔写 burst，取决于它的 WREQ 数量。每个 WREQ 都按最多 256 个 beat 的容量
预留一个组装槽。WDATA 消息移入预留的组装槽后，即可归还消息 FIFO 的 credit，
从而避免长 burst 超过 WDATA credit 窗口时发生死锁。WREQ credit 在整笔请求提交后归还。
读请求提交后归还 RREQ credit。可提交的请求数还受全局 outstanding 数量限制。响应缓存
最多可保存相同数量的完整 burst；响应序列化完成后才释放 outstanding 槽。
同一 RP 内，同 ID、同方向的响应按接收顺序返回；同 ID 请求尚未完成时，跨 RP 也遵守桥的顺序约束。

## 精度与边界

这是由时钟驱动的桥和 Target、事件驱动的 UCIe，以及事务级串行存储组成的联合行为仿真。
内存模型一次处理一个 burst，延迟由固定访问时间和每 beat 的处理时间组成；不能用于
预测流水线 HBM 的性能。FH 保存序号和重放标志。CRC 按半帧使用 CRC16-CCITT 校验，详见[字节格式](systemc/wire_contract.md)。
全链路采用协调启动。UcieLink 中有事务时，不支持单端热复位。未实现独占和原子语义。

## 接口与实现

| 模块 | 实现 | 端口/作用 |
|---|---|---|
| AXI 事务 BFM、自检与顶层 | `systemc/tb/tb_full_link.cpp` | AW/W/AR 请求、B/R 响应；500MHz，低有效复位 |
| 请求发起侧桥 | `systemc/include/axi2flit.h` | AXI 请求与消息转换、响应恢复 |
| 桥与 UCIe 之间的 Adapter | `systemc/integration/ucie_aou_adapter.h` | Flit ready/valid ↔ 250B FDI FIFO，不负责主机到 AXI 的转换 |
| 双向 UCIe | `reference/ucie-model/src/ucie_link.h` | PHY、CRC、序号、ACK/NAK、重放 |
| 存储侧响应端 | `systemc/integration/aou_target.h` | `link_rx/link_tx`、`mem_req/mem_rsp` |
| 简单内存 | `systemc/integration/simple_burst_memory.h` | `request/response` FIFO，单请求串行服务 |

顶层创建四个 `sc_fifo<FdiFlit>` 并进行连接：

```text
Adapter.fifo_tx  → soc_tx → UcieLink.soc_tx_in
Adapter.fifo_rx  ← soc_rx ← UcieLink.soc_rx_out
Target.link_rx    ← mem_rx ← UcieLink.mem_rx_out
Target.link_tx    → mem_tx → UcieLink.mem_tx_in
Target.mem_req    → requests → Memory.request
Target.mem_rsp    ← responses ← Memory.response
```

`SimpleMemRequest`：包含 write、rp、address（id/addr/len/size/prot/cache/qos/lock/user）以及
write_beats（data/strobe/user）。`SimpleMemResponse`：包含 write、rp、id、写响应 resp/user，或
read_beats（每个 beat 的 data/resp/user）。读请求不携带写数据，写响应也不携带读数据。
每次成功写入 FIFO 的事务只交付一次。如果接收方没有可用空间，就保留原事务。Target 不会主动
访问 SoC 内存，但仍会在发送方向上发布初始 credit，并在释放缓冲区后再次发布 credit。

当前测试使用的内存地址窗口从 **0x1234567800000000 起，大小为 128KiB**，启动时内容全零；默认访问时间为
`20ns + 2ns × beat数`，stress 模式为 `80ns + 2ns × beat数`。数据和 strobe
按 AXI lane 的顺序排列。窄访问时，有效 lane 随地址变化。本模型规定，窄读时无效 lane 返回零。
越界整笔返回 DECERR=3，不产生部分写副作用；不支持的 LOCK 返回 SLVERR=2。
USER 按测试约定由地址 USER 回送为 BUSER/RUSER，这不代表所有内存控制器都必须如此。

地址窗口和 AXI 时钟取自 `FullLinkTb` 的常量与构造配置，并非当前命令行参数。接入新主机时，应在联合顶层配置其可访问的地址范围，并同步修改后端和参考状态。当前没有外部模型选择开关，直接运行以下命令仍会使用原 BFM 和简单内存。

AXI 请求必须使用 INCR，按 SIZE 对齐，且不得跨越 4KB 边界。SIZE 不得超过总线宽度。违反任一要求时，桥会立即报错（fail-fast）。
受 4KB 边界限制，全宽单 burst 的最大 beat 数分别为 128/64/32。256 beat 用例使用 4B 窄访问，因此符合要求。
RP0～RP3 是同一存储窗口中相互隔离的通路，并非四份独立内存。

## 如何运行

在项目根目录执行，依赖安装及 `SYSTEMC_HOME` 设置见[接入说明](systemc/integration/README.md)：

```bash
# 默认256bit、RP1、无误码。终端直接显示逐组结果。
make full-link

# 指定数据宽度、资源平面和压力/错误注入。
make WIDTH=1024 FULL_LINK_ARGS="--rp 2 --stress --replay" full-link

# 256/512/1024 × RP1/2/4 无误码，以及每个位宽的 RP2 压力+重放，共12种配置。
# 每种配置重新运行全部12组用例；生成独立日志，任一失败立即返回非零。
make full-link-all

# 有意破坏一处参考读数据；只有观察到数据不匹配且仿真失败，控制测试才通过。
make full-link-negative

# 从已有 VCD 生成无需联网、无需第三方 Python 包的浏览器波形页。
make full-link-wave
make WIDTH=1024 FULL_LINK_VCD=sim/full_link_1024_rp2_stress_replay.vcd full-link-wave
```

产物保存在 `systemc/sim/`，文件名包含位宽、RP 和场景，与桥功能测试的 `waveform.vcd` 分开保存。

```text
full_link_256_rp1.vcd              原始逐信号波形
full_link_256_rp1.csv              仅记录真实 AXI 握手的事件日志
full_link_256_rp1.log              full-link-all 保存的文本日志
full_link_256_rp1.html             full-link-wave 生成的交互查看页
full_link_1024_rp2_stress_replay.*  压力+重放配置的独立产物
```

CSV 数据按总线宽度以十六进制表示，最右侧为 lane0；`strb_bits` 是由高 lane 到低 lane
排列的 0/1 字符串。R 行的地址和 beat 索引根据已接收的 AR 推导，并非 R 通道的额外信号。
B 通道不携带地址，因此 B 行的地址记为 0。根据 BID 和对应 ID 的待完成写请求队列，可以找到关联的 AW。W 行记录的是原 AW 的突发首地址。要得到每一拍的实际地址，还需结合拍号和 SIZE 计算。

`preflight` 汇总桥和链路组件回归，`full-link-all` 运行完整链路功能回归；两者需分别执行。

独立交付后，可通过 `make UCIE_DIR=/新路径/ucie-model full-link-all` 更换链路位置，
无需修改 C++ 源码。相对路径以 `systemc/` 为基准；补丁检查位置和 UCIe 所需的
`aou_format6.h` 路径由构建入口自动定位，详见[接入说明](systemc/integration/README.md)。

## 性能结果的适用范围

`make -C systemc report` 生成 `systemc/sim/perf_report.txt`，使用简化链路
`LinkPacer + FlitDelayLine + RemoteAouModel`。1024bit 桥基线读/写吞吐为
42.66/42.40 GB/s，口径 B 为 94.79%/94.22%，均通过现有门限；这些数值不代表全链路
测试的持续吞吐。`full-link-all` 报告功能计数、错误与重放情况以及背压覆盖情况，
不进行稳态带宽门限考核。

可根据 AXI CSV 测量实际事务延迟。例如，在默认 256 位/RP1 的 TC2 中，AW→B 为 52 ns、
最后一个 W→B 为 48 ns、AR→R 为 48 ns，均包含链路、适配器、Target 和内存服务时间。
这些数值仅供默认配置参考，按成功握手计时；更换模型、时钟或调度后应重新测量，不能视为固定的接口延迟。
端到端延迟不能直接与桥内 TX/RX 延迟比较，也不能将包含主动等待或背压的
功能用例总字节数除以总时长，作为链路最大吞吐。

测量联合仿真性能时，应分别施加持续读、持续写和混合流量，设置预热阶段与统计窗口，并允许配置未完成请求数（outstanding）。
还应分别报告 AXI 有效字节吞吐、协议载荷效率、桥内延迟和端到端延迟。简单内存
一次串行处理一个 burst，会限制测试结果。例如，在 1024 位、16 拍配置下，纯内存服务上限为
2048 B ÷ (20 ns + 16×2 ns) ≈ 39.38 GB/s（尚未计入其他开销）。若要求该配置下的全链路
吞吐达到桥基线 42GB/s，内存服务能力将成为瓶颈。需改用足够快的性能后端，或明确系统目标。

## 用例与验收点

| TC | 激励 | 自检内容 |
|---|---|---|
| 1 | 未写地址单拍读 | 零初始化 |
| 2 | 单拍写后读 | 完整数据、ID、USER、响应和 LAST |
| 3 | 2/4/16 beat 与全宽 4KB 最大 burst | beat 数、跨 Flit 处理、逐字节读回 |
| 4 | 初始写、部分 strobe 覆盖、全零 strobe 覆盖 | 被屏蔽字节保持原值 |
| 5 | 地址偏移 4B 的窄 burst | lane 旋转、部分掩码、全宽回读 |
| 6 | 256 beat × 4B | 写请求组装与 credit 窗口循环，无长 burst 死锁 |
| 7 | 最后一字节恰好位于 4KB 末尾 | 合法边界读写 |
| 8 | 窗口外读写、高 32bit 不同但低地址相同 | DECERR、无有效地址别名破坏 |
| 9 | 多个 AW 排队、独立读写重叠、跨 RP | AW/W 配对、多笔 outstanding 及 ID 关联 |
| 10 | 同ID连续读写 | 同方向同ID响应顺序 |
| 11 | 长时间 BREADY/RREADY=0，随后随机 ready | 背压稳定性、credit 耗尽与恢复、无重复 |
| 12 | 固定随机种子的合法 burst/strobe/发送间隔 | 可复现的组合覆盖 |

无误码配置会关闭噪声、抖动、ISI 尾项和 skew。`--replay` 启用固定 seed=7 的 2% 额外
Flit 误码注入；`--stress` 将四个公开 FDI FIFO 和两个内存 FIFO 的深度缩至 1，retry
buffer 设为 8，反馈延迟设为 256 UI，并增加内存延迟和随机响应背压。
错误注入场景的验收条件是**确实出现 CRC 错误和重放，同时 AXI 数据仍全部正确**。
不能要求该场景的 CRC 错误计数为 0。默认无误码场景则必须满足 CRC 错误数为 0。

scoreboard 仅根据 SoC 侧 AW/W 握手更新独立的字节地址参考表，并根据 AR 握手建立期望读数据。
它不读取目标内存内容，也不复用消息编解码器来计算期望值。所有五个通道都会检查
valid 受背压时数据是否稳定；还会检查 W beat 数、WLAST、R beat 数、RLAST、
B/R 的 ID、USER 和 RESP，以及逐字节数据。结束时检查 AXI、Target、Memory 的事务数是否一致，
并在链路排空后等待一段静默期，以捕获迟到的重复响应。

## 如何判读结果和波形

完整运行成功时应出现：

```text
[PASS] TC1 ...
...
[PASS] TC12 ...
FULL_LINK: 12 cases / 0 errors
ALL FULL-LINK TESTS PASSED
```

任意数据或协议检查失败，或等待超时，都会返回非零退出码。仅看到某个 TC 的 PASS 还不够，还需检查
最终汇总；覆盖率或计数检查可能在全部用例结束后才发现错误。日志中的
`Simulation stopped by user` 是 SystemC 在测试程序调用 `sc_stop()` 时给出的常规提示，
表示程序请求停止仿真，不能仅凭这条提示判断测试通过；成功和失败路径都可能调用 `sc_stop()`，应以最终汇总和退出码为准。

在浏览器中直接打开 HTML，默认显示 TC2；可选择用例、输入起始时间和跨度、缩放或平移，
并将鼠标悬停在总线区间上查看完整值。HTML 以十六进制字符串保留 64bit 地址和 1024bit 数据，
不会经过 JavaScript 浮点数转换。也可使用 GTKWave 查看原始 VCD：

```bash
gtkwave systemc/sim/full_link_256_rp1.vcd
```

在 GTKWave 的 `SystemC/axi` 中加入 awvalid/awready/awaddr/awlen、wvalid/wready/wdata/
wstrb/wlast、bvalid/bready/bid/bresp、arvalid/arready/araddr/arlen 以及 rvalid/rready/
rdata/rid/rlast/rresp；再加入 clk、rst_n、testcase。总线显示方式选择十六进制。
结构体中 C++ 字段的容器位宽可能大于 AXI 字段的逻辑位宽，例如 ID 使用 16 位容器，但有效位宽为 10 位。

建议先查看 TC2：AW 握手一次，W 握手一次且 WLAST=1；随后 BVALID/BREADY 握手，BRESP=0；
之后 AR 握手一次，R 握手一次且 RLAST=1，RDATA 与先前的 WDATA 相同。再查看 TC3：
握手次数应等于 LEN+1，且只有最后一拍的 LAST=1。最后查看 TC11：在 VALID=1 且 READY=0 的
多个周期内，数据、ID 和 LAST 均保持不变；READY 恢复后，每个 VALID 与 READY 同时有效的上升沿都会接收一拍。
计数必须依据**上升沿上的 VALID&&READY**，不能按 VALID 高电平持续时间或信号跳变次数计算。

## 默认配置的核对方法

`full-link-all` 运行 12 种配置 × 12 组用例，共 144 组配置内用例。默认测试内容在每种配置下产生 55 笔写、66 笔读；256 位 RP1 的预期握手计数为 AW=55、W=1219、B=55、AR=66、R=1241。接入自定义主机后，请按其实际请求重新计算期望数，不要沿用这组固定值。

无误码场景要求 CRC 错误数为 0；三种位宽的 RP2 压力与重放场景要求确实发生 CRC 错误和重放，同时最终 AXI 错误数为 0。具体错误帧数、重放数和延迟应以本次日志为准，不能作为不同后端或调度条件下的固定验收值。

每条 256 位读数据占 8 个粒度单位，48 个粒度单位的载荷区可容纳整数条这样的消息，因此不要求该配置产生跨帧响应。512/1024 位压力配置则必须观察到响应跨帧。负向记分板测试必须实际检出指定数据错误并返回预期失败退出码，不能只确认程序退出。

以上是当前行为链路与简单存储的验收方法，不能证明新主机或新后端已通过验收。测试未覆盖多随机种子长时间运行、热复位、DRAM 引脚时序、独占和原子执行以及 RTL 时序。新模型的验收方法见[联仿交接约定](全链路联合仿真接入指南.md#11-联仿交接约定)，性能判据见[验证文档](systemc/verification.md)。
