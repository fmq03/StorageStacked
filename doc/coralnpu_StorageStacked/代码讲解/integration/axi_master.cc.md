# axi_master.cc：NPU 的读写请求怎样变成 AXI 信号

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
源码：[integration/axi_master.cc](../../../../coralnpu_StorageStacked/integration/axi_master.cc)。

`axi_master.cc` 接收 NPU 的 16 字节原生访存请求，将其转换为 AXI 握手，并在响应收齐后把实际数据与完成状态送回设备。下文沿请求接收、拆拍、发送、等待和返回的顺序说明处理过程。

## 启动时和每个时钟周期做什么

构造函数调用 `coralnpu_create` 创建设备并注册 `submit` 和容量查询回调。随后，`coralnpu_configure_tcm` 将 ITCM 取指延迟和 DTCM 数据读延迟分别写入 RTL 端口。设备库核对端口值后返回模型参数，主端将其保存为 `npu_model.json`，再调用 `coralnpu_load` 装载用户 ELF。

[设备封装](../../../../coralnpu_StorageStacked/coralnpu/hw_sim/core_mini_axi_wrapper.h)的 `SetTcmLatency` 将 N 个周期换算为 N − 1 拍额外等待。例如 DTCM 设置为 3 周期时，核心的读请求保持 2 拍，在第 3 拍被接收，数据在下一拍返回。DTCM 写入和装载 ELF 不经过这个等待计数器。

`tick` 在 AXI 时钟上处理总线，`nativeTick` 在 NPU 时钟上推进设备。设备停止时若仍有未完成的外部访问，主端会报告错误。

## 一次请求经过哪些步骤

| 函数或阶段 | 实际动作 |
| --- | --- |
| `submit` | 检查在途容量及地址是否按 16 字节对齐，分配 1..1023 范围内的空闲 AXI ID，并保存数据、掩码和原生 ID。 |
| 加入队列 | 写请求分别加入 AW 和 W 队列，读请求加入 AR 队列；同时记录同方向、同原生 ID 请求的先后顺序。 |
| `drive` | 设置地址、ID、LEN=burst_beats−1 和 SIZE=log2(16/burst_beats)，然后逐拍发送 INCR burst。 |
| `tick` | 只有 VALID 和 READY 同时有效时才推进拍计数。全部 R 拍收齐，或所有 W 拍发送完且收到 B 响应后，请求才标记为就绪。 |
| `retire` | 仅当请求位于 order 队首且已就绪时，才调用 coralnpu_complete 返回结果并释放在途槽。 |
| `nativeTick` | 先将已就绪的请求返回设备，再调用 coralnpu_step；设备结束时记录完成 tick、cycles 和 mailbox。 |

## 16 字节怎样放进 256 位 AXI

AXI 数据总线为 256 位，即 32 字节。原生请求是 16 字节对齐的 16 字节块，因此 lane=`address % 32` 为 0 或 16。
`axi.burst_beats` 可取 1、2、4、8、16，默认 4。每拍传 `beatBytes=16/burst_beats` 字节；
第 b 拍取原生块的 `offset=b*beatBytes`，放到 `lane=(address+offset)%32`。
WSTRB 从原生 mask 的对应片段得到，再左移本拍 lane。R 数据按同样位置逐拍拼回 16 字节。
默认 LEN=3、SIZE=2，即四拍、每拍四字节；只有末拍置 WLAST/RLAST。
一笔原生请求仍对应一个 burst，没有把多个原生请求合并。

## 存储忙时怎样等待

stalls 打开时，按 ID 奇偶让 AW 或 W 延迟 3 周期，形成写地址领先或写数据领先两种情况。
RREADY 按 cycle%7>=3，BREADY 按 cycle%5>=2 开关，产生确定性返回背压。
槽位达到 outstanding 时原生容量回调拒绝继续送入请求，并记录 capacityDenials。

## 会保存哪些记录

`config/npu_model.json` 记录 L0 开关和容量、两块 TCM 的容量和读延迟。`traces/npu_requests.csv` 只记录外部请求和响应，包含原生序号、原生 ID、AXI ID、数据、mask 和响应码。片上 L0 命中、ITCM 回填和 DTCM 访问不会单独出现在这份 CSV 中。
`transactions.csv` 记录每笔请求从收到到交回 NPU 的过程；这类请求通常是 16 字节、1 个 AXI 段。
每个 AXI 段对应一个 burst，实际拍数由 `burst_beats` 决定。段数与数据拍数不是同一个概念。
AXI 响应就绪后，适配器可能还要等待同一原生 ID 前面的请求完成，并等到下一个 NPU 时钟，才会将结果交回 NPU。

```mermaid
flowchart TD
  A["NPU：16B 请求 + mask"] --> B["容量检查与 ID 分配"] --> C["AW/W 或 AR 独立握手"]
  C --> D["公共 AXI 存储后端"] --> E["R/B 返回，标记 ready"]
  E --> F["按原生 ID 顺序 retire"] --> G["NPU 使用真实返回值继续执行"]
```

## 从地址算出数据落在哪些字节

假设原生请求从 `0x90000010` 写 16 字节，原生 mask 为 `0x000f`：

```text
AXI 总线宽度 = 32 字节
lane = 0x90000010 % 32 = 16
原生第 0～3 字节 → 总线第 16～19 字节
WSTRB = 0x000f << 16 = 0x000f0000
默认 burst_beats = 4，每拍 4 字节
AWLEN = 3，表示四拍
AWSIZE = 2，表示 2^2=4 字节
第 0 拍 WSTRB = 0x000f << 16 = 0x000f0000
后续三拍的本例字节掩码为 0；四拍仍全部按握手发送
```

数据块有 16 字节，但只有 mask 为 1 的四字节允许改变内存。
收到读返回时，桥逐拍提取四字节，收齐 16 字节后再交给设备。
掩码位置和数据位置必须一起移动，否则可能数值正确但写错地址。

## 两个时钟函数各做什么

`tick` 在 AXI 时钟边沿观察握手；只有 VALID 和 READY 同时为 1 才推进队列。
R 每次握手只增加 `rbeat`；末拍收齐后设置 ready 和 axiDone。
B 返回时要求 `wbeat==burst_beats`，确认全部写数据已经发送。
`nativeTick` 在设备时钟边沿先 retire 已就绪的返回，再推进设备。
这让设备在拿到真实数据之后才继续相应的执行。

容量用尽时，回调会暂时拒绝接收请求，上游需要等待空位。
`capacityDenials` 记录容量受限的观测，不等于数据错误或丢失请求数。

## 怎样在两份 CSV 中找同一笔请求

`npu_requests.csv` 用 sequence 标识原生请求，wire_id 给出本次 AXI ID。
`transactions.csv` 用 substream 保留原生 sequence，id 是 AXI ID。
先用 sequence 关联上游收发，再用 ID 与时间区间对应 AXI 事件。
ID 可以复用，因此长期日志不能只按一个 ID 全局合并。
