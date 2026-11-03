# AXI2FLIT 设计

## 1. 范围与模型形式

本组件实现请求发起侧桥 `Axi2Flit`。共享集成工程提供链路适配器 `UcieAouAdapter`、存储侧响应端 `AouTarget`，位于 [`integration/src/adapters/`](../../../../integration/src/adapters)；参考内存 `SimpleBurstMemory` 位于 [tests/support](../../../../integration/tests/support)。协议链路测试由 [`tb_full_link.cpp`](../../../../integration/tests/protocol_link/tb_full_link.cpp) 实例化它们及 UcieLink。

```text
SoC AXI 主机 / 测试激励
          ⇅ AXI 五通道
      Axi2Flit
          ⇅ 帧有效/就绪信号
   UcieAouAdapter
          ⇅ sc_fifo<FdiFlit>
       UcieLink
          ⇅ sc_fifo<FdiFlit>
       AouTarget
          ⇅ SimpleMemRequest / SimpleMemResponse FIFO
   SimpleBurstMemory / 存储后端适配器
```

桥与响应端按时钟推进，测试默认周期为 2ns。UcieLink 按配置的时间单位处理链路事件，简单内存按整笔突发等待访问延迟。所有模块运行在同一个 SystemC 时间轴上；信号级握手与事务队列共同表达背压。接口时序可按时钟观察，内部实现属于行为模型，不用于推导 RTL 综合时序。

## 2. SoC 对外接口

`Axi2Flit` 对主机表现为 AXI 从端。AW/W/AR 的有效信号和数据由主机驱动，桥返回就绪信号；B/R 的有效信号和数据由桥驱动，主机返回就绪信号。

主机开发使用[SoC 侧接口对接表](../SoC侧接口对接表.md)核对全部字段、位宽、字节 lane 与启动方式。本节概述模块边界；协议违例处理以入口检查实现为准。

| 通道 | 数据端口及类型 | 握手端口 |
|---|---|---|
| 写地址 | `aw_ch: AxChannel` | `aw_valid`、`aw_ready` |
| 写数据 | `w_ch: WChannel` | `w_valid`、`w_ready` |
| 写响应 | `b_ch: BChannel` | `b_valid`、`b_ready` |
| 读地址 | `ar_ch: AxChannel` | `ar_valid`、`ar_ready` |
| 读数据 | `r_ch: RChannel` | `r_valid`、`r_ready` |

还有 `clk` 和低有效 `rst_n`。只有上升沿的独立 `valid && ready` 表示接受一次传输，结构体内同名字段不控制顶层握手。发送方在背压期间保持有效信号及完整数据稳定。

地址为 64 位字节地址，ID 有效宽度 10 位，USER 为 16 位。数据宽度由 `AXI_DATA_WIDTH_CFG` 选择 256/512/1024 位，每个数据数组元素对应一个字节通道；WSTRB 在 C++ 中每字节占一个数组元素，零表示屏蔽，非零表示有效。编码和顺序跟踪使用 ID 的低 10 位，主机应在这个范围内分配 ID。

AXI 请求须为 INCR，`SIZE <= log2(总线字节数)`，地址按 SIZE 对齐，整个突发不能跨 4KB。`LEN+1` 表示拍数，范围 1～256。W 按 AW 接受顺序配对，WLAST 必须与 AWLEN 一致。当前桥取得 AW 路由后才会接受对应 W，主机不能等待 W 握手后才发 AW。上述格式违例会触发致命报告，不自动生成 AXI 错误响应。

RP 表示资源平面，共支持 1～4 个，默认 1 个。AW/AR 通过 `QOS % RP_COUNT` 路由；W 从 AW 顺序队列继承 RP。同方向、同 ID 尚有未完成事务时必须保持 RP 不变，违例由顺序检查器计数。读写间没有隐含全局完成顺序，需要写后读依赖时应等待 B 响应。

## 3. 桥内处理

### 发送路径

AW、AR、W 分别由时钟线程接收，经 `MsgBuilder` 生成消息，进入每 RP 的发送 FIFO。请求和写数据 FIFO 每类每 RP 均为 16 项；写路由队列保存 RP 和剩余拍数。

`FlitPacker` 每个 RP、每类消息有一个队头暂存槽，按消息所需粒度检查credit。调度优先级为读请求、写请求、写数据，同类消息在 RP 间轮询。某个 RP 缺credit时可继续选择其他 RP；固定类型优先级不提供任意负载下的公平带宽保证。

每拍最多装入 8 条新消息。输出寄存器和在建帧分别保存状态，背压期间输出保持不变，在建帧仍可继续填充。消息放不下时，剩余粒度在下一帧 G0 续传，该片段不设置新消息起点。无可选消息时发送已部分填充的帧，默认不额外等待攒包。

### 接收路径

`FlitUnpacker` 用一个接收暂存寄存器保持入站帧，`AouStreamDecoder` 根据消息起点及首字节推导消息长度，并保存跨帧续传状态。解析只依赖传输字节，不依赖发送对象中的 `used_granules`、ID 跟踪字段或内存布局。

解析完成后，响应进入对应 RP 的 RDATA/WRESP FIFO，credit更新送往打包器。credit事件使用待发送队列和非阻塞 FIFO 写入；消息或事件尚未排空时保持接收占用并撤销就绪信号。RP=4 时一帧可产生 80 条合法credit事件，内部事件 FIFO 深度为 64，须允许跨周期排出。

B/R 线程解码响应并保持输出至 AXI 握手。只有响应被主机接受后，才归还相应接收credit。请求消息应交给存储侧响应端；发起侧解包器将不支持的入站业务类型计为解析错误。

## 4. credit与容量

credit按 `[RP][WREQ/RREQ/WDATA/RDATA/WRESP]` 分开管理，1 credit表示 1 个 5 字节粒度。两种写数据格式共用 WDATA credit，管理消息不消耗业务credit。发送credit不足时暂停对应消息，不能将 FIFO 可写等同于对端还有消息容量。

复位后接收容量进入待发布状态，分批发送直至累计公布完整容量。平时优先用业务帧头捎带credit；桥发送路径空闲且有待归还量时，等待两个周期后发送专用credit消息。单字段编码支持的数量见[字节格式](wire_contract.md)。

默认链路为 16 通道、24GT/s、每符号 1 位，聚合裸带宽 48B/ns，256 字节帧周期约 5.333ns。容量预算为：

```text
credit环路预算 = LINK_TAT_NS + 3 × 帧周期 = 40ns + 16ns = 56ns
消息折算裸字节数 = 消息粒度数 × 5 × 256 / 240
RDATA FIFO 深度 = floor(环路预算 × 裸带宽 / 消息折算裸字节数) + 1 + 4
WRESP FIFO 深度 = floor(环路预算 / 2ns) + 4
```

`messages_in_flight()` 使用取整数后加一的保守计算，整除时也保留一项余量。

| 数据宽度 | 每条读数据粒度 | RDATA FIFO 项/RP | RDATA credit/RP | WRESP FIFO 项及credit/RP |
|---:|---:|---:|---:|---:|
| 256 | 8 | 68 | 544 | 32 |
| 512 | 14 | 41 | 574 | 32 |
| 1024 | 27 | 23 | 621 | 32 |

这是本模型的容量预算，实际链路排队和后端时延需要在联合环境中测量。消息credit、FDI FIFO 槽位和链路重试缓冲分别以粒度、帧和未确认帧计数，彼此独立。

## 5. 链路边界

`UcieAouAdapter` 将桥的帧信号转换为完整 250 字节 `FdiFlit`，并连接链路 SoC 侧的两个 FIFO。发送端以寄存就绪信号预约 FIFO 空位，在握手沿写入；接收端从 FIFO 取出后保持一拍，最快在下一 AXI 上升沿交付。因此适配器的接收路径包含一个 AXI 周期及可能的相位等待。

链路 Reset/Training 状态不接受新传输，Active/Degraded 允许传输。已公布的发送就绪必须兑现，状态改变时可能完成一次已经预约的握手。启动流程先保持桥和响应端复位，链路训练完成后再释放。

逻辑内容固定为 10 字节帧头加 240 字节载荷。链路将其散布到 256 字节物理帧，填写序号、重放标志和两段 CRC。`transaction_id`、VC 和业务类型元数据用于链路跟踪，不用于恢复 AXI 消息语义。完整字段和连接表见[字节格式与接口](wire_contract.md)。

## 6. 存储侧响应端

`AouTarget` 直接连接链路存储侧的收发 FIFO，无需额外的帧握手适配器。它解包请求、组装写突发、提交后端，并将写状态和逐拍读数据重新打包。

每 RP 分别有 4 个读请求槽、4 个写请求槽和 64 粒度的写数据接收空间。每笔写请求预留其完整突发所需空间，最大 256 拍。写数据按 RP 内写请求顺序配对，搬入突发组装区后归还 WDATA credit。完整请求提交成功后归还请求credit，长突发可分批穿过有限写数据窗口。

全局最多保留 8 笔已提交、响应尚未全部序列化的事务。每拍最多提交一笔内存请求，在读写方向和 RP 间轮询。响应按方向、RP、ID 匹配最早未完成请求；后端须保持同组完成顺序，不同 ID 可以乱序完成。发送优先选择写响应，然后选择读响应，各 RP 轮询。末条响应跨帧时，须等续传全部写入发送 FIFO 后才释放未完成事务槽。

内存只执行被请求的访问，因此这里只需要响应端；响应端仍会主动发送初始credit和归还credit。

## 7. 存储对外接口

定义位于 `simple_mem_if.h`。`AouTarget.mem_req` 为 `sc_fifo_out<SimpleMemRequest>`，`mem_rsp` 为 `sc_fifo_in<SimpleMemResponse>`；内存模型分别绑定同一请求/响应 FIFO 的另一端。

逐字段类型、功能、与外部存储 Request/Response 的映射及可选方案见[存储侧接口对接表](../存储侧接口对接表.md)。当前可绑定接口为整笔突发 FIFO，保留 LEN、SIZE 和逐拍数据；隐藏链路字段的逻辑 burst 接口尚未实现，仅保留地址/总长度的字节接口也需要包装层转换，两者不能与当前类型混用。

| 类型 | 字段与含义 |
|---|---|
| `SimpleMemRequest` | `write` 方向、`rp`、`address` 地址及 AXI 属性、`write_beats` 整笔写数据 |
| `SimpleMemWriteBeat` | 完整总线宽度的 `data`、逐字节 `strobe`、`user` |
| `SimpleMemResponse` | `write`、`rp`、`id`、写 `resp/user`、整笔 `read_beats` |
| `SimpleMemReadBeat` | 完整总线宽度的 `data`、本拍 `resp/user` |

FIFO 成功写入表示接受排队，返回响应表示操作完成，不使用事务结构体内的 valid/ready 握手。读请求不携带写数据；写响应不携带读数据；读响应须恰好有 LEN+1 拍。后端接口是整笔完成形式，逐拍回调模型需要在适配器中聚合响应。

RP 表示链路资源平面，不代表独立存储器。单 RP 配置下请求及响应使用 RP0；外部存储模型可以通过适配器隐藏 RP、AXI ID 和 USER，但适配器仍须恢复响应的 RP、ID 和约定的 USER，不能直接丢弃这些信息。

简单内存的默认地址窗口从 `0x1234567800000000` 开始，大小 128KiB，启动全零。一次串行服务一笔，等待 `20ns + 2ns × 拍数` 后访问数据，再向响应 FIFO 写入；响应背压会延长下一笔的开始时间。压力场景固定访问项为 80ns。

窄访问保留总线字节通道，未参与读取的字节返回零。写入只更新有效选通字节；越界访问返回 DECERR，不执行部分写入；LOCK 请求和访问范围外的有效选通返回 SLVERR。该内存先检查整笔写事务再更新数据，多个错误同时出现时以代码中的检查顺序决定状态。地址 USER 回送 BUSER/RUSER，WUSER 被传递到后端但简单内存不使用它。

接入其他主机时替换 AXI 激励，并根据主机接口转换为这五个信号通道。接入存储模型时替换简单内存；能直接支持现有类型的模型可绑定 FIFO，否则由适配器处理数据布局、拒绝重试及响应恢复，仅在后端限制要求时拆分请求。模型或包装层须保存真实数据，按匹配的方向、RP 和 ID 返回完整响应。整笔交付不限制后端只能串行服务，后端并发须满足容量与顺序约定。

## 8. 配置与限制

`link_config.h` 提供 `AOU_LINK_LANES`、`AOU_LINK_RATE_GTPS`、`AOU_LINK_BITS_PER_SYMBOL`、`AOU_LINK_TAT_NS`。`make_aou_ucie_config()` 构造匹配配置，`require_aou_ucie_config()` 检查链路格式、通道数、速率与调制。修改编译参数须重编全部关联模块。

桥本地复位清空消息队列、写路由、credit事件、顺序表及打包/解包状态，随后重新发布容量。本地复位测试要求对端同步清理事务；全链路只支持启动协调，运行期间复位需要重建完整链路。

AXI 端口不提供额外的接口激活/停用握手；UcieLink 已有链路训练和状态输出，两者不是同一层次。项目未实现运行期间速率切换、完整 QoS 策略、真实 DRAM 控制器及引脚时序。简单内存不执行独占语义。验证范围、性能判据及结果适用条件见[验证文档](verification.md)，共同配置和接入验收见[联仿交接约定](../../../../integration/docs/全链路联合仿真接入指南.md#11-联仿交接约定)。
