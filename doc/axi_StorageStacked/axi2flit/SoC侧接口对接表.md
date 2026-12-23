# SoC 侧接口对接表

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/axi2flit/`](../../../axi_StorageStacked/axi2flit/)。

本文面向主机模型、AXI 激励和 trace 回放器开发者，介绍端口与字段、字节布局、握手顺序及顶层接线。
接口定义见 [axi2flit.h](../../../axi_StorageStacked/axi2flit/systemc/include/axi2flit.h) 和 [axi_if.h](../../../axi_StorageStacked/axi2flit/systemc/include/axi_if.h)；接线与监视示例见 [tb_full_link.cpp](../../../axi_StorageStacked/axi2flit/systemc/tb/tb_full_link.cpp)。

本表描述内部 `Axi2Flit` 结构体端口，供组件开发使用。独立项目对外提供固定 256 bit 的 `storage_axi::AouBackend` 信号端口，ID 有效范围为 1～1023；端口约定见 [INTERFACE.md](../INTERFACE.md)。外部处理器保留各自的 AXI master，并使用同一套公共存储实现。

## 1. 模块边界与端口方向

```text
主机模型 / AXI BFM / 主机适配器
                 ⇅ 本文的 AXI 五通道
             Axi2Flit
                 ⇅ 帧握手
          UcieAouAdapter ⇄ UcieLink ⇄ AouTarget ⇄ 存储后端
```

BFM（Bus Functional Model，总线功能模型）负责产生总线访问并处理握手，无需模拟完整 CPU。`UcieAouAdapter` 位于桥与 UCIe 之间，不负责将主机接入 AXI。

下表所列方向均相对于 `Axi2Flit`。各端口通过顶层创建的 `sc_signal<T>` 连接；时钟也可绑定 `sc_clock`。每条信号只能由一方驱动。

| 功能 | 桥输入：主机/顶层驱动 | 桥输出：桥驱动 | 对象类型 |
|---|---|---|---|
| 时钟与复位 | `clk`、`rst_n` | — | `bool`，复位低有效 |
| AW 写地址 | `aw_valid`、`aw_ch` | `aw_ready` | 握手为 `bool`，载荷为 `AxChannel` |
| W 写数据 | `w_valid`、`w_ch` | `w_ready` | 握手为 `bool`，载荷为 `WChannel` |
| B 写响应 | `b_ready` | `b_valid`、`b_ch` | 握手为 `bool`，载荷为 `BChannel` |
| AR 读地址 | `ar_valid`、`ar_ch` | `ar_ready` | 握手为 `bool`，载荷为 `AxChannel` |
| R 读数据 | `r_ready` | `r_valid`、`r_ch` | 握手为 `bool`，载荷为 `RChannel` |

这五组通道彼此独立，不能用一个 `Axi4Beat` 对象代替整组顶层端口。通道结构体自带的 `valid/ready` 成员不控制顶层握手；主机填写请求时可保留这些成员的默认值，接收响应时也只根据上表所列的独立端口判断握手。

所有包含本项目公共接口头文件的模块必须使用相同的 `AXI_DATA_WIDTH_CFG`，并采用兼容的 C++/SystemC 构建配置。外部模型本身可以使用不同位宽，由适配器负责转换。`D = AXI_DATA_BYTES = AXI_DATA_WIDTH / 8`，可取 32、64 或 128；运行期间不能更改该值。

## 2. 请求与响应字段

### AW/AR：`AxChannel`

| 字段 | C++ 容器 / 有效范围 | 功能及接入要求 |
|---|---|---|
| `id` | `uint16_t` / 0～1023 | AXI ID。高位不能用于区分请求；上游 ID 位宽较大时需进行映射 |
| `addr` | `uint64_t` / 64 位 | 系统物理字节地址；地址窗口由顶层和后端共同约定 |
| `len` | `uint8_t` / 0～255 | 拍数减一；单拍填 0，256 拍填 255 |
| `size` | `uint8_t` / 0～log2(D) | 每拍字节数的 log2；4B 填 2，32B 填 5 |
| `burst` | `uint8_t` / 当前为 1 | 仅 INCR，地址按拍递增 |
| `lock` | `uint8_t` / 1 位 | 普通访问填 0；当前简单内存不执行独占访问，非零时返回访问错误 |
| `cache` | `uint8_t` / 4 位 | 内存属性；当前桥会传递该字段，简单内存不执行缓存策略 |
| `prot` | `uint8_t` / 3 位 | 保护属性；当前简单内存不检查访问权限 |
| `qos` | `uint8_t` / 4 位 | 通过 `qos % rp_count` 选择资源平面；首次接入时可填 0 |
| `user` | `uint16_t` / 16 位 | 地址附加信息；当前简单内存会将其回送到 BUSER/RUSER |

未使用的属性须显式初始化。AXI 通道能够表达某项属性，不代表后端已实现相应语义；主机适配器不能将原子、一致性或其他不支持的特殊访问默认当作普通读写处理。

### W/B/R 载荷

| 对象字段 | C++ 容器 | 功能及接入要求 |
|---|---|---|
| `w_ch.data` | `uint8_t[D]` | 本拍完整总线数据，每项一个字节 |
| `w_ch.strb` | `uint8_t[D]` | 每个数据字节对应一项，0 表示禁用，非零表示启用；不是打包位图 |
| `w_ch.last` | `bool` | 仅突发最后一拍为 true |
| `w_ch.user` | `uint16_t` | 写拍附加信息；当前简单内存不使用 |
| `b_ch.id` | `uint16_t`，有效 10 位 | 对应 AWID |
| `b_ch.resp` | `uint8_t`，有效 2 位 | 整笔写事务的响应状态 |
| `b_ch.user` | `uint16_t` | 写响应附加信息 |
| `r_ch.id` | `uint16_t`，有效 10 位 | 对应 ARID |
| `r_ch.data` | `uint8_t[D]` | 本拍完整的总线读数据 |
| `r_ch.resp` | `uint8_t`，有效 2 位 | 本拍读响应状态 |
| `r_ch.last` | `bool` | 仅读突发最后一拍为 true |
| `r_ch.user` | `uint16_t` | 本拍读响应的附加信息 |

当前普通存储配置使用 OKAY=0、SLVERR=2、DECERR=3，不提供独占访问成功的执行语义。R 通道没有独立的字节掩码，主机须根据已接受的 AR 地址、SIZE 和拍号提取有效字节。B/R 响应也不携带地址，主机须保存请求上下文。

## 3. 窄访问与数据字节布局

对于本项目支持的对齐 INCR 突发，设 `S = 1 << size`，拍号 n 从 0 开始：

```text
本拍首地址 A[n] = addr + n × S
本拍起始 lane  = A[n] % D
data[lane + j] 对应内存地址 A[n] + j，0 <= j < S
```

当前要求 S 不超过 D，且地址按 S 对齐，因此每拍都不会跨越其总线字节组。合法写选通只能落在本拍的访问 lane 内；建议将范围外的字节初始化为零，并关闭对应选通。全零选通仍是一笔需要正常完成的写拍，不能跳过该拍或漏发 LAST。

例如：256 位总线（D=32），首地址为测试窗口基址加 `0x1C`，`size=2`、`len=1`，写入两个 4B 拍：

| 拍号 | 相对窗口基址的偏移 | 使用的 lane | 数据按地址递增 | 对应 RTL WSTRB 位图 |
|---:|---:|---|---|---|
| 0 | `0x1C` | 28～31 | `11 22 33 44` | `0xF0000000` |
| 1 | `0x20` | 0～3 | `55 66 77 88` | `0x0000000F` |

表中地址偏移相对于窗口基址。C++ 中应逐项设置 `strb[28..31]` 或 `strb[0..3]`，不能把整个选通位图写入单个数组元素。存储侧字段名为 `strobe`，与 SoC 侧的 `strb` 不同，但表示相同的字节选通。

当前简单内存执行窄读时，只在相应 lane 返回有效数据，其余 lane 填零。CSV/VCD 中总线十六进制字符串最右侧对应 lane0；这与按地址递增顺序打印连续 payload 字节不同。消息序列化字节顺序也不会改变上述 AXI 字节位置。

## 4. 握手、顺序与完成

1. 在每个时钟上升沿，独立通道上的 `VALID && READY` 表示接受一拍。VALID 连续为 1 时，每个满足条件的上升沿都计为一次握手，不能只按信号跳变计数。
2. 当 `VALID && !READY` 时，发送方须保持 VALID 和完整载荷，直到握手发生。主机不能等到 READY 拉高后才提供一个已经可以发送的请求，以免双方互相等待。
3. AW 和 W 独立握手。当前桥先接受 AW 并确定写路由，之后才接受相应的 W。主机可以提前拉高 WVALID 并等待，但必须独立推进 AW，不能等 W 握手后才发送 AW。
4. W 按 AW 的接受顺序配对，一笔突发的写数据不能与另一笔交错。每笔突发须恰好传送 `len+1` 拍，且仅末拍的 LAST=1。
5. 写事务在 BVALID/BREADY 握手时对主机完成；读事务在 RVALID/RREADY/RLAST 同时成立的上升沿完成。仅看到 BVALID 或 RLAST 不足以释放请求上下文。
6. 同方向、同 ID 的未完成请求必须保持 RP 不变；相同 ID 的响应按请求顺序匹配，不同 ID 的响应顺序不一定与请求发起顺序一致。使用单 RP 时仍可有多笔 outstanding 请求。
7. 读写之间没有隐含的全局顺序。若读请求依赖先前的写入，应等待相应 B 响应完成后再发送该读请求；仅使用相同 ID 并不能建立跨读写方向的依赖。

主机可提前拉高 BREADY/RREADY，也可施加有限背压；背压会占用链路响应资源。桥的 READY 会随队列、路由和 credit 状态变化，接入方不应假设固定的接受周期或返回延迟。

请求合法性由 [axi_contract.h](../../../axi_StorageStacked/axi2flit/systemc/include/axi_contract.h) 检查。非 INCR、SIZE 超限、地址未对齐、跨 4KB 以及 WLAST 不匹配都会在入口触发致命报告，不会自动返回 DECERR。格式合法但访问超出后端窗口时，当前简单内存会通过 B/R 返回 DECERR。同 ID 请求跨 RP 违例会记录在 `bridge.order_violations()` 中。顶层验收时须确认该值为 0。

## 5. 顶层装配、启动与交接

目前没有可直接复用的统一 `FullLinkSystem` 导出模块，完整实例化位于 `FullLinkTb`。新增主机顶层时，应参考其中的模块和接线来替换 stimulus/ready_driver 的驱动职责，并保留监视器；不得让原 BFM 和新主机同时驱动同一组信号。

`tb_full_link.cpp` 中使用的端口绑定形式如下。这里只示例 AW，完整连接须覆盖第 1 节所有端口及内部帧接口：

```cpp
sc_signal<bool> aw_valid, aw_ready;
sc_signal<AxChannel> aw_payload;
bridge.aw_valid(aw_valid);
bridge.aw_ready(aw_ready);
bridge.aw_ch(aw_payload);
```

顶层应在创建模型前设置时间分辨率，并驱动公共时钟；启动时保持桥、Adapter 和 Target 处于复位状态，待 UCIe Active 后再于确定的时钟相位释放复位。现有测试使用 1fs 分辨率和 2ns 时钟，在下降沿驱动主机信号、在上升沿观察握手；接入方可沿用这一方式，避免同沿采样歧义。启动后的 credit 交换由现有链路模块完成，主机只需遵守 READY 信号。

时钟周期、AXI 位宽和地址窗口由顶层配置。当前默认值不是 SoC 模型必须采用的硬件参数；修改周期后应重新核对容量预算和性能门限。有在途事务时，不能只复位一端。

主机开发者负责交付完整字段映射、请求与响应上下文、地址映射和数据初始化约定、并发与背压策略，以及 AXI 监视结果。模型结束后，还须等待 B/R 响应完成，并排空链路和后端的在途事务。两侧共同配置和分阶段验收方式见[联仿交接约定](全链路联合仿真接入指南.md#11-联仿交接约定)。
