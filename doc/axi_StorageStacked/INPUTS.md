# 项目输入：AXI 信号、配置与 SMOKE 驱动

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/`](../../axi_StorageStacked/)。

[返回文档目录](README.md)。

本文说明 `VERSION=1.0.0` 对应的输入接口，先介绍 AXI 五通道，再说明独立运行时使用的 JSON 格式。
完整的输入、输出和检查流程可结合[输出说明](OUTPUTS.md)、[接口契约](INTERFACE.md)和[SMOKE 开发指南](03-从零添加SMOKE测试.md)阅读。

## 1. 本项目接收什么

本项目接收 **AXI4 子集的五通道实际信号**，将访存请求经 AXI2Flit 和 UCIe 链路发送到
在线 mem_sim，再沿原链路返回结果。地址、数据、掩码、ID、握手和时钟都是模型的实际输入。

```text
处理器驱动的 MasterPorts ─────────────────────────┐
                                                 ↓
JSON → FileMaster → Signals → AouBackend → AXI2Flit → UCIe → mem_sim
                     ↑                              返回 B / R
                     └────────────────────────────────────┘
```

两种接入方式使用同一套存储实现：

| 接入方式 | 用户提供的输入 | 适用场景 |
|---|---|---|
| SystemC 信号集成 | `clk`、`resetn`、AXI 输入信号、`StorageConfig` | 由 gem5+Vortex 或 CoralNPU 等主设备驱动 |
| 独立文件运行 | 一个 JSON 文件和结果目录 | 无处理器环境下的读写试验、SMOKE 和接口验收 |

JSON 是独立测试驱动的输入格式，存储模块本身没有 JSON 端口。文件驱动会在仿真中生成 AXI 握手，
而不是直接写入内存模型。Python 中的字节级参考模型只用于比较返回结果，不会向存储侧提供读数据。
本项目的输入不包括 ELF、指令、神经网络或 TLM payload；这些由上游驱动处理。

## 2. 信号级输入

以下信号方向均以存储侧的 `storage_axi::AouBackend` 为参照。
声明位于 [axi_signals.hh](../../axi_StorageStacked/storage_axi/axi_signals.hh)。

| 输入信号 | 位宽 | 含义与要求 |
|---|---:|---|
| `clk` | 1 | AXI 时钟；传输在上升沿 `VALID && READY` 同时为真时发生 |
| `resetn` | 1 | 低有效复位；当前接口不支持运行中取消在途事务 |
| `awaddr` | 64 | 写 burst 首地址，须按每拍字节数对齐 |
| `awid` | 16 | 写事务 ID；允许值为 1～1023 |
| `awlen` | 8 | 写拍数减一；0 表示 1 拍，255 表示 256 拍 |
| `awsize` | 3 | 每拍字节数的 log2；允许值为 0～5，即 1～32 字节 |
| `awburst` | 2 | 必须为 1，即 INCR 递增地址 burst |
| `awvalid` | 1 | AW 地址负载有效；等待 `awready` 期间须保持负载不变 |
| `wdata` | 256 | 本拍 32 个总线字节通道的数据；低 8 位对应 lane 0 |
| `wstrb` | 32 | bit i 为 1 时，允许写入 `wdata[8*i+7:8*i]` 对应的字节 |
| `wlast` | 1 | 当前写 burst 的最后一拍为 1 |
| `wvalid` | 1 | 写数据有效；等待 `wready` 期间须保持数据、掩码和末拍标志不变 |
| `bready` | 1 | 主设备可接收写响应；可置 0 对 B 通道施加反压 |
| `araddr`、`arid` | 64、16 | 读 burst 首地址和 ID；限制与写地址通道相同 |
| `arlen`、`arsize`、`arburst` | 8、3、2 | 读拍数减一、每拍大小和 INCR 类型 |
| `arvalid` | 1 | AR 负载有效；等待 `arready` 时须保持负载不变 |
| `rready` | 1 | 主设备可接收一拍读数据；可置 0 对 R 通道施加反压 |

AW 与 W 是独立通道，不能把 AW 接收理解为写完成。当前桥接按 AW 顺序接收 W，
尚未接收 AW 时，桥接可以暂时拉低 WREADY；主设备须持续保持 WVALID 和负载不变。
W 通道没有 WID。主设备负责分配 ID，只有在 B 通道或 R 通道最后一拍完成握手后，才能回收并复用该 ID。
不得重复使用仍处于活跃状态的 ID。

地址规则如下：

- `bytes_per_beat = 1 << AxSIZE`，`beats = AxLEN + 1`。
- 首地址必须按 `bytes_per_beat` 对齐。
- `address % 4096 + bytes_per_beat * beats <= 4096`，一个 burst 不跨 4 KiB。
- 整笔访问必须位于 `[base, base+size)`；结构合法但超出窗口时返回 DECERR。
- 对齐、burst 类型等结构错误不能作为普通 DECERR 用例处理；文件入口会拒绝此类请求，直接连接信号的集成方必须遵守接口契约。
- 不提供外部 lock/cache/prot/user/qos 端口；资源平面根据 `ID % planes` 选取。

### 2.1 字节顺序、窄拍与掩码

第 `b` 拍的有效数据在总线上的起始字节通道如下：

```text
beat_address = address + b * (1 << size)
lane = beat_address % 32
总线字节 [lane + j] = 当前拍的第 j 个输入字节
```

例如，向 `0x9000001c` 写入 4 字节 `aa bb cc dd`，`size=2`：

| 拍内字节 j | 绝对地址 | 总线 lane | 输入数据 | JSON strobe=5 是否写入 |
|---:|---|---:|---|---|
| 0 | `0x9000001c` | 28 | `aa` | 是 |
| 1 | `0x9000001d` | 29 | `bb` | 否，保留原值 |
| 2 | `0x9000001e` | 30 | `cc` | 是 |
| 3 | `0x9000001f` | 31 | `dd` | 否，保留原值 |

文件中的拍内掩码 `5=0b0101` 会转换为总线掩码 `WSTRB=5<<28=0x50000000`。
直接连接信号时，驱动必须自行放置数据和掩码。若原数据为 `1c 1d 1e 1f`，
写入后回读应为 `aa 1d cc 1f`，而不是完整替换为 `aa bb cc dd`。

## 3. 独立运行的 JSON 输入

入口为 [scripts/run.py](../../axi_StorageStacked/scripts/run.py)，信号产生器为
[examples/axi_storage.cc](../../axi_StorageStacked/examples/axi_storage.cc) 中的 `FileMaster`。

```bash
# 在 axi_StorageStacked 仓库根目录执行
./run.sh setup
./run.sh build
./run.sh run --input examples/roundtrip.json --output results/my-roundtrip
```

结果目录必须尚不存在。省略 `--output` 时，入口会自动生成带时间戳的新目录；相对路径按调用命令时的
工作目录解析。`setup` 只检查基础工具和源码是否存在。实际编译依赖由 `build` 验证。
编译需要 Linux x86-64、C/C++20 编译器、CMake ≥ 3.20、make、Python 3 和 Boost 头文件。

输入顶层只允许 `config` 和 `transactions`；未知字段会报错。
`config` 可以省略或为空，`transactions` 必须是非空数组。
文件驱动会按顺序逐笔完成事务，因此响应顺序与输入顺序相同。

```json
{
  "config": {"standard": "hbm4", "response_stall_cycles": 3},
  "transactions": [
    {"command": "write", "id": 1, "address": 2415919104,
     "size": 2, "data": ["29000000"], "strobe": [15]},
    {"command": "read", "id": 2, "address": 2415919104,
     "size": 2, "beats": 1, "expected": ["29000000"]}
  ]
}
```

这里的 `2415919104` 等于 `0x90000000`。JSON 数字须使用十进制整数，不接受 `0x...` 数字语法、
十六进制字符串地址、浮点数，也不能用布尔值代替整数。数据字符串按地址从低到高排列：
`"29000000"` 表示字节 `29 00 00 00`；若按小端 uint32 解释，其值为十进制 41。模型按字节存储数据。

### 3.1 每笔事务的字段

| 字段 | 类型与默认值 | 约束、作用 |
|---|---|---|
| `command` | 必填字符串 | 只能是 `read` 或 `write` |
| `address` | 必填整数 | 0～2^64−1；须满足对齐、4 KiB 和窗口规则 |
| `id` | 整数，默认 1 | 1～1023 |
| `size` | 整数，默认 5 | 0～5；表示 AxSIZE，不是字节数 |
| `beats` | 写事务默认 `len(data)`，读事务默认 1 | 1～256；表示实际拍数，不是 AxLEN |
| `data` | 写事务必填字符串数组 | 每拍一个字符串，每个恰好包含 `2*(1<<size)` 个十六进制字符；不带 `0x` |
| `strobe` | 写事务可选整数数组，默认每拍全 1 | 数量须等于 beats；每项范围为 `0..(1<<(1<<size))-1`；掩码针对拍内字节 |
| `expected` | 读可选字符串数组 | 格式同 data；这是检查器的期望值，不输入存储模型 |
| `expected_response` | 整数，默认 0 | 0～3；这是检查器的预期响应，不会改变存储侧处理 |

写事务不允许 `expected`，读事务不允许 `data` 或 `strobe`。
无论是否提供 `expected`，检查器都会将所有 OKAY 读返回与独立的字节级参考模型比较。
参考模型初始值为零，仅在写响应成功后按掩码更新。
设置 `expected_response: 3` 可测试合法的窗口外访问，但不能借此绕过对结构非法请求的检查。
解析器接受预期响应值 1，并不代表支持独占访问；当前公开接口没有 EXOKAY 场景。

### 3.2 config 字段、默认值和单位

以下是 Python 文件入口允许的范围；通过范围检查后，具体内存配置还须通过原生 mem_sim 的检查。

| 字段 | 默认值 | 允许范围／含义 |
|---|---|---|
| `base` | 2415919104 (`0x90000000`) | 0～2^64−1，AXI 窗口首地址 |
| `size` | 805306368 (`0x30000000`) | 1～2^64−1 字节，且 `base+size <= 2^64−1`；默认窗口为 768 MiB |
| `planes` | 2 | 1～4，AoU 资源平面数量 |
| `replay` | false | 布尔值；true 启用链路错误注入以验证重放 |
| `standard` | `hbm4` | `hbm3`、`hbm4`、`lpddr5`、`lpddr6` |
| `slots` | 8 | 1～1023，内存桥接可容纳的 burst 槽位数 |
| `channels` | 2 | 1～64，传递给原生内存配置的通道数 |
| `scale` | 1 | 1～1024，内存时序缩放系数；不改变 AXI 时钟周期 |
| `queue` | 4 | 1～1024，原生内存提交队列的配置值 |
| `response_hold` | 0 | 0～1000000，原生访存完成后额外等待的内存 step 周期数 |
| `period_fs` | 2000000 | 2～10^9，须为偶数；AXI 时钟周期，默认 2 ns |
| `max_ticks` | 200000000000 | 1～10^15，仿真绝对时间 watchdog 上限，单位为 fs；默认 200 μs |
| `response_stall_cycles` | 3 | 0～100000，文件主设备观察到 BVALID/RVALID 后额外等待的 AXI 周期数 |

`response_stall_cycles` 不等于日志中记录的每次响应实际停顿周期数。文件主设备观察到 VALID 后
才改变 READY，因此采样边沿也会计入停顿；当前配置为 3 时，每次 B/R 实际有 4 个 `VALID && !READY`
采样沿。即使设为 0，文件驱动的接收时序仍可能产生停顿。

`max_ticks` 包含启动复位和训练时间，不是每笔事务各自的超时。仿真按步长推进，
检查点可能略晚于上限；该参数用于防止仿真持续等待，不能作为精确的完成时刻约束。
命令行 `--scale 4` 会覆盖 JSON 中的 scale。`--replay` 会将 replay 设为 true。
短 SMOKE 不启用重放；如需观察实际重放事件，请运行完整验收中的 replay 场景。

### 3.3 C++ 集成时的配置对应关系

`StorageConfig` 定义在 [storage_config.hh](../../axi_StorageStacked/storage_axi/storage_config.hh)。
`base/size/planes/replay` 与 JSON 字段同名；`standard/slots/channels/scale/queue/response_hold`
依次对应 `memsim_standard/memsim_slots/memsim_channels/memsim_scale/memsim_queue/memsim_response_hold`。
此外，`trace_dir` 必须设为已创建且可写的结果目录；`memory_backend` 当前必须设为 `memsim`。

`period_fs`、`max_ticks`、`response_stall_cycles` 是文件测试程序的参数，不属于 `StorageConfig`
字段；处理器集成时，调用方负责提供时钟、超时和 READY 策略。Python 入口的完整范围检查不会自动
应用于自定义 C++ 主设备。集成方必须遵守相同的接口契约和原生内存限制。

生命周期顺序如下：

1. 构造任何 SystemC 模块前，设置 `sc_set_time_resolution(1, SC_FS)`。
2. 创建结果目录、`Signals`、时钟、主设备和 `AouBackend`，绑定端口并注册波形。
3. 保持 `resetn=false` 至少 3 个 AXI 周期，同时推进仿真，直到 `ready()` 表示链路就绪。
4. 在非采样沿解除复位，然后发起 AW/W/AR 请求，并通过 B/R 握手回收事务。
5. 等所有 B/R 事务完成后，调用 `finish(directory)` 保存统计和内存镜像，并关闭波形。

文件驱动实际先复位 3.5 个周期，再按周期等待训练。独立程序链接仓库内的一套 SystemC；
gem5 则使用自身的 SystemC 编译公共源码，同一进程不能同时加载两套内核。

## 4. 本次 SMOKE 的输入与运行

固定输入为 [examples/smoke.json](../../axi_StorageStacked/examples/smoke.json)，固定入口为
[scripts/smoke.py](../../axi_StorageStacked/scripts/smoke.py)。该入口复用现有文件驱动，无需任何处理器项目。

```bash
# 在 axi_StorageStacked 仓库根目录执行
./run.sh build
./run.sh smoke
# 或指定尚不存在的目录：
./run.sh smoke --output results/my-smoke
```

`smoke` 只接受可选参数 `--output`，以固定验收向量和覆盖要求。需要编辑事务或配置时，
请复制 JSON，再用 `./run.sh run --input <文件> --output <新目录>` 运行；通用 run 不会生成 SMOKE 专用摘要。
SMOKE 要求使用正常的 Python 断言模式。不得通过 `PYTHONOPTIMIZE` 或 `python -O` 关闭检查。

| 顺序／ID | AXI 操作 | 输入与目的 |
|---:|---|---|
| 1 | 从 `0x90000000` 读 2×32 字节 | 显式期望 64 个零字节，检查新进程的初始存储状态 |
| 2 | 向相同地址写 2×32 字节 | 第一拍 `00..1f`，第二拍 `20..3f`，全字节使能 |
| 3 | 从相同地址读 2×32 字节 | 显式期望刚写入的 64 字节，检查多拍与跨 32 字节边界 |
| 4 | 向 `0x9000001c` 写 1×4 字节 | `aabbccdd`、拍内 strobe=5，只更新第 28、30 字节 |
| 5 | 从 `0x90000000` 读 2×32 字节 | 检查掩码生效，且其余 62 字节（包括整个第二拍）保留 |
| 6 | 从 `0x9000001c` 读 1×4 字节 | 显式期望 `aa1dcc1f`，检查窄拍返回的总线字节位置 |

所有事务都在默认窗口内，预期响应均为 OKAY。两笔写入和四笔读取会产生
AW=2、W=3、B=2、AR=4、R=7 次握手。每次 B/R 响应都会主动施加反压。
本次 SMOKE 对源码入口、验收流程和仿真内存产生的具体变化见
[OUTPUTS.md 的改动说明](OUTPUTS.md#6-smoke-对项目做了哪些更改)。

## 5. 常问的格式问题

### --input 能不能直接填五通道信号？

当前不支持。`--input` 接收事务 JSON 文件的路径；`FileMaster` 随后生成真实的五通道握手。
目前没有逐周期 CSV/VCD 回放的解析入口。若上游已有信号，可通过 SystemC `Signals/MasterPorts`
绑定公共端口，并按 [INTERFACE.md](INTERFACE.md) 中的说明处理时钟、复位和握手。

### 两个 size 为什么不同？

`config.size` 表示整个存储窗口的字节数；`transactions[i].size` 表示每拍大小的编码。
例如，存储窗口可以是 805306368 字节，而一次请求每拍只读 4 字节：

| 事务 size | 每拍字节数 | 每拍 data 字符数 | 全写时 strobe |
|---:|---:|---:|---:|
| 0 | 1 | 2 | 1 |
| 1 | 2 | 4 | 3 |
| 2 | 4 | 8 | 15 |
| 3 | 8 | 16 | 255 |
| 4 | 16 | 32 | 65535 |
| 5 | 32 | 64 | 4294967295 |

每个十六进制字符表示 4 bit，所以两字符表示一字节。
两拍写请求的 `data` 数组须包含两个字符串。若提供 `strobe`，也须包含两个整数。

### 与处理器项目的配置可以直接互换吗？

不可以。AXI 独立输入的顶层字段是 `config/transactions`；
处理器项目的顶层字段则包括 `program`、设备、`axi`、`ucie`、`memsim` 等组。
AXI 独立入口允许省略 `config` 中的默认字段；两个计算项目则要求提供完整配置。
AXI 的 `--input` 路径相对于调用命令时的目录解析。计算项目的 `--config` 路径相对于选中的 `user/项目` 解析。

完整入门例子见 [环境配置与独立负载入门](01-环境配置与独立负载入门.md)。
