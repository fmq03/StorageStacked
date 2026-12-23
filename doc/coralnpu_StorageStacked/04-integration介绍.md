# integration 介绍

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../coralnpu_StorageStacked/)。

[返回文档目录](README.md)。

`integration/` 负责连接 CoralNPU 设备和公共 AXI 存储，并提供 SystemC 仿真入口。在 CoralNPU 源码目录中，修改 `user/<项目>/config.json` 后执行 `./user/run.sh <项目>`。运行器根据配置选择设备库、设置片上存储器的读延迟，再装载 ELF 程序。

取指 L0 缓存、指令紧耦合存储器（ITCM）和数据紧耦合存储器（DTCM）位于设备模型内部。只有访问外部存储的请求才经过 `axi_master.cc` 中的 AXI 主端。分析一笔读请求时，先确定它访问的存储器，再选择相应的信号和日志。

```text
integration/
├── CMakeLists.txt
├── config.hh
├── main.cc
├── axi_master.hh
├── axi_master.cc
├── storage.hh
└── storage.cc
```

```mermaid
flowchart LR
    A["user/run.sh：配置与 ELF"] --> B["main.cc：核对模型与时钟参数"]
    B --> C["storage.cc：组装模块"]
    D["CoralNPU 设备接口"] <-->|端口设置、ELF 装载、请求与响应| E["axi_master.cc"]
    C --> E
    E <-->|AXI256 五通道| F["axi_StorageStacked"]
    F <--> G["AXI2Flit → UCIe → 在线 MEMSIM"]
    C --> H["监控记录与 VCD"]
    B --> I["completion.json"]
```

## 1. CMakeLists.txt：构建运行器

构建配置接收公共存储路径 `STORAGE_PATH` 和四个 `LINK_*` 参数，通过 `add_subdirectory` 编译公共源码，并关闭其独立 CLI。随后将 `main.cc`、`axi_master.cc` 和 `storage.cc` 编译成 `coralnpu_sim`，链接 `StorageStacked::axi` 与所选原生设备库。

[rtl_build.py](../../coralnpu_StorageStacked/coralnpu/runtime/rtl_build.py) 按 `npu` 中的硬件参数选择设备库，通过 `NPU_NATIVE_LIBRARY` 交给 CMake。

| 配置项 | 对模型的影响 |
|---|---|
| `fetch_l0_enabled`、`fetch_l0_kib` | L0 默认关闭。开启时可选 1、2、4、8 KiB，默认 1 KiB。按每行 16 字节计算，分别对应 64、128、256、512 行。关闭时，容量取值不参与设备库选择。 |
| `itcm_kib`、`dtcm_kib` | ITCM 和 DTCM 的容量配对为 8/32、512/512 或 1024/1024 KiB，默认 8/32 KiB。容量决定片上存储器的大小及地址布局。 |
| `itcm_latency_cycles`、`dtcm_latency_cycles` | 在设备创建后分别设置取指和数据读取的周期数。仅改变读延迟时复用同一 RTL 模型。 |

例如，ITCM 和 DTCM 各 512 KiB、取指 L0 为 4 KiB 时，设备库的构建目标是 `//native:i512-d512-l01-c4k.so`。RVV 和浮点支持由构建选项决定。运行器的参数校验流程见 [main.cc 代码讲解](代码讲解/integration/main.cc.md)。

```mermaid
flowchart LR
    A["公共存储路径 + UCIe 参数"] --> B["CMakeLists.txt"]
    C["三个 .cc + 设备库 + 公共存储库"] --> B
    B --> D["coralnpu_sim"]
```

## 2. config.hh：接入参数

`ConfigParams` 继承公共项目的 `StorageConfig`。基类保存存储窗口、内存和链路参数，派生类保存设备和 AXI 时钟周期、两项 TCM 读延迟、仿真时间上限、在途请求数、burst 拍数、反压开关和 ELF 路径。

`main.cc` 将设备频率和 AXI 周期换算为飞秒（fs）。默认设备频率为 500 MHz，设备周期和 AXI 周期均为 2,000,000 fs。两项 TCM 读延迟分别取 1～256 的整数，单位是 NPU 时钟周期，缺省值均为 1。按 500 MHz 计算，3 周期对应 6 ns。

```mermaid
flowchart LR
    A["StorageConfig：公共存储参数"] --> C["ConfigParams"]
    B["设备与 AXI 周期、TCM 读延迟、ELF、在途数"] --> C
    C --> D["Master + Demo"]
```

## 3. main.cc：读取配置并推进仿真

`sc_main` 从命令行接收 `resolved.json` 和结果目录。它将全局时间分辨率设为 1 fs，把 JSON 转成 `ConfigParams`，并检查 UCIe 编译参数。

创建 `Demo` 前，入口调用 `coralnpu_configuration()`，核对设备库中的 L0 开关、生效容量、ITCM 和 DTCM 容量，以及 RVV 和浮点支持。L0 关闭时，配置文件可以保留下次开启时的容量，设备库报告的生效容量为 0 KiB。加载的模型与要求不符时，运行器停止并在 `logs/run.log` 中记录原因。

创建 `Demo` 后，SystemC 推进到设备结束或超时。运行器将时钟和总线配置写入 `config/config.json`，将链路参数写入 `config/ucie_config.json`。设备结束且 mailbox 为 `0x600d0000` 时，`checks/completion.json` 记录执行成功。独立校验器核对计算、协议、存储和波形后，才给出 `summary.json` 中的最终验收状态。

```mermaid
flowchart LR
    A["resolved.json + 结果目录"] --> B["转换参数，检查 UCIe 配置和设备模型"]
    B --> C["创建 Demo，推进 SystemC"]
    C --> D{"设备完成且状态正确？"}
    D -->|是| E["收尾记录，退出 0"]
    D -->|否或超时| F["记录失败，非零退出"]
```

## 4. axi_master.hh：设备主端的数据结构

声明 `Master` 模块及其 AXI 主端端口。
`Txn` 保存一笔请求的地址、16 字节数据、掩码、设备 ID、AXI ID、读写拍计数和时间。
`active` 保存未完成请求，`awq/wq/arq` 管理通道队列，
`order` 保证同一读写方向、同一设备 ID 的完成顺序。
统计字段提供接收数、完成数、最大在途数和容量拒绝次数。

```mermaid
flowchart LR
    A["设备请求"] --> B["Txn"]
    B --> C["active：在途表"]
    B --> D["AW / W / AR 队列"]
    C --> E["order：按设备 ID 保序完成"]
```

## 5. axi_master.cc：请求与响应转换

`Master` 创建设备后调用 `coralnpu_configure_tcm()`。[设备封装](../../coralnpu_StorageStacked/coralnpu/hw_sim/core_mini_axi_wrapper.h) 将各自配置的周期数减 1，写入 `io_itcm_wait` 和 `io_dtcm_wait` 两个 8 位端口。回读核对通过后，`Master` 保存 `config/npu_model.json` 并装载 ELF。

两个读端口均在握手后的下一拍返回数据。设置为 N 周期时，端口在握手前增加 N − 1 拍等待。

- [SCore.scala](../../coralnpu_StorageStacked/coralnpu/hdl/chisel/src/coralnpu/scalar/SCore.scala) 控制 ITCM 取指。L0 关闭时，取指请求直接访问 ITCM。开启后，命中请求由 L0 响应，未命中时才向 ITCM 请求回填。若加载存储单元同时使用指令总线，取指还要等待仲裁。
- [CoreAxi.scala](../../coralnpu_StorageStacked/coralnpu/hdl/chisel/src/coralnpu/CoreAxi.scala) 控制核心发出的 DTCM 读请求。等待期间保持地址，到握手时只发出一次读操作。DTCM 写入、主机装载 ELF 和外部 AXI 事务均不插入这段等待。

设备主端和 AXI 接口分别按各自的时钟推进。收到 16 字节对齐的外部请求后，主端分配空闲 AXI ID（1～1023），根据 `axi.burst_beats` 发出 INCR burst。地址通道的 `AxLEN=burst_beats-1`，每拍传输 `16/burst_beats` 字节。默认 4 拍，对应 `AxLEN=3`、`AxSIZE=2`。

每一拍的数据按该拍地址放到 32 字节 AXI 总线的对应字节位置，写掩码同步移动。
只有 W 握手成功才推进写拍计数；末拍置 WLAST，空闲时清零。
读侧按 RID 独立收集所有拍，核对 RLAST 并累计响应状态。
写侧等 B 握手、读侧等所有 R 握手后，按设备 ID 顺序调用
`coralnpu_complete`。达到 `outstanding` 上限时停止接收新请求。

`stalls=true` 会错开发送 AW/W，并周期性拉低 BREADY/RREADY，用于验证反压。
运行结束后，`traces/npu_requests.csv` 和 `traces/transactions.csv` 记录外部请求、返回及时间。片上取指和数据读取的时序见[验证说明](08-验证说明.md)。

```mermaid
flowchart LR
    A["设备请求：地址、数据、掩码"] --> B["容量检查，分配 AXI ID"]
    B --> C["AW/W 或 AR 握手"] --> D["公共存储处理"]
    D --> E["B/R 返回真实状态与数据"]
    E --> F["按原设备 ID 顺序完成"] --> G["coralnpu_complete"]
```

## 6. storage.hh：仿真模块声明

声明顶层 SystemC 模块 `Demo`。
它持有一组 AXI 信号 `Signals`、AXI 时钟、复位信号、设备主端 `Master`、
公共存储 `AouBackend`、协议监控器 `AxiMonitor` 和 VCD 句柄。
对 `main.cc` 提供完成状态、设备周期数、mailbox 和 `finish()`。

```mermaid
flowchart TD
    A["Demo"] --> B["时钟 + 复位 + Signals"]
    A --> C["Master"]
    A --> D["AouBackend"]
    A --> E["AxiMonitor + VCD"]
```

## 7. storage.cc：连线、复位与收尾

将主端和公共存储绑定到同一组 AXI 信号，并连接时钟和复位。
开始时保持复位 3.5 个 AXI 周期，再等待存储链路 ready 后释放。
同时注册外部 AXI、内部链路和时钟复位波形。

`finish()` 收尾公共存储日志，将主端统计交给监控器，并关闭 VCD；重复调用不会重复收尾。
主要输出包括 `axi_wave.vcd`、`axi_events.csv`、`protocol_summary.json`，
以及公共存储生成的 Flit、MEMSIM、DRAM／DFI 记录。

```mermaid
flowchart LR
    A["构造并连接 Master、存储、监控器"] --> B["保持复位，等待链路 ready"]
    B --> C["释放复位，记录信号活动"]
    C --> D["finish：存储收尾 + 主端统计 + 关闭 VCD"]
```

修改连接行为后，从仓库根目录执行 `./build.sh --test`。
只修改用户 JSON 时，直接运行对应项目即可；UCIe 编译参数变化由入口自动处理。

## 跟着一笔读请求读源码

设备发起外部读取时，桥接模块将地址和传输长度转换成 AXI 信号，等存储侧返回数据后，再按设备接口要求交回相应字节。

CoralNPU 原生接口一次交给桥一个 16 字节对齐的块。例如地址 `0x90000010`，
默认桥发 `ARLEN=3`、`ARSIZE=2`，在四次 R 握手中分别读取总线 lane 16～19、
20～23、24～27、28～31，收齐 16 字节后再按设备 ID 的顺序交回。
原生 RTL 接口仍提交固定 16 字节请求；适配器实现窄拍 INCR 转换，不合并多个原生请求。
AXI 返回已经到达后，可能仍需等待更早的同 ID 请求和下一次设备时钟。

| 到哪个阶段 | 应观察什么 |
|---|---|
| 上游发出请求 | 地址、读写方向、长度、来源 ID |
| 桥正式接收 | 是否还有在途容量、分配了哪个 AXI ID |
| 地址握手 | `ARVALID && ARREADY` 的时钟上升沿 |
| 数据握手 | `RVALID && RREADY`；核对 ID、字节、响应码、末拍 |
| 上游收到完成 | 返回时间与数据；此后才释放相应事务资源 |

“反压”表示接收方暂时无法接收数据，因此发送方需要等待。
波形上 `VALID=1, READY=0` 表示正在等；`VALID=1, READY=1` 才传走一拍。
AW/W 可以分别等待，写地址握手不表示写操作完成，还要等 B 响应。

## 遇到问题，定位到具体文件

| 问题 | 首先阅读 |
|---|---|
| L0 或 TCM 容量与预期不符 | 对照 `config/resolved.json`、`build/rtl.json` 与 `config/npu_model.json`，检查 `main.cc` 的模型选择核对结果 |
| TCM 读取周期与预期不符 | 检查 `config/npu_model.json` 的两项读延迟，再查 `axi_master.cc` 的设备配置调用和对应读端口 |
| 请求进了桥，却没有 AXI 地址 | `axi_master.cc` 的容量判断、复位与发送队列 |
| 返回字节位置不对 | `axi_master.cc` 的 lane 和掩码转换 |
| 仿真末尾还有在途请求 | 完成处理、队列释放和 `finish` 的调用顺序 |
| VCD 找不到关键信号 | `storage.cc` 的 trace 注册和波形关闭 |

修改本目录后回根目录重新构建。修改后应重新核对数值结果和存储链路。编译成功只能说明构建通过，不能证明时序和返回数据正确。
