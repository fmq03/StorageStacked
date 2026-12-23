# config.hh：仿真参数从哪里来

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
源码：[integration/config.hh](../../../../coralnpu_StorageStacked/integration/config.hh)。

`ConfigParams` 保存设备时钟、片上存储器读延迟和外部存储接口参数。`main.cc` 从 `resolved.json` 读取这些值，创建 `Demo` 时传给 `Master`。

## 结构关系

`ConfigParams` 继承公共项目的 `StorageConfig`，沿用其地址窗口、链路资源和 MEMSIM 参数。NPU 的取指和数据读延迟使用设备周期计时，AXI 的拆拍和反压使用总线周期计时。

## 设备与 AXI 主端字段

| 字段 | 初始值 | 用途 |
| --- | --- | --- |
| `period` | 2000000 fs | AXI 时钟周期，默认值为 2 ns |
| `device_period` | 2000000 fs | NPU 时钟周期，默认周期对应 500 MHz |
| `itcm_latency_cycles` | 1 周期 | 核心从 ITCM 取指所需的周期数，取值 1～256。L0 命中时无需访问 ITCM。 |
| `dtcm_latency_cycles` | 1 周期 | 核心从 DTCM 读取数据所需的周期数，取值 1～256。写入和主机装载保持原有时序。 |
| `max_ticks` | 20000000000000 fs | 仿真的最长时间 |
| `outstanding` | 16 | 桥接器可同时处理的请求上限 |
| `burst_beats` | 4 | 每个原生 16 字节请求的 INCR burst 拍数；可取 1、2、4、8、16 |
| `stalls` | true | 启用可重复的等待和反压条件 |
| `kernel` | 空字符串 | 本次运行所用 program.elf 的路径 |

## 从 StorageConfig 继承的主要字段

| 字段 | 公共结构初始值 | 含义 |
| --- | --- | --- |
| `base / size` | `0x90000000 / 0x30000000` | 外部存储窗口的起止地址为 0x90000000 和 0xbfffffff |
| `planes / replay` | `2 / false` | AoU 资源 plane 数量及错误重传开关 |
| `memsim_slots / memsim_channels` | `8 / 2` | 后端可同时处理的 burst 数及存储通道数 |
| `memsim_scale / memsim_queue` | `1 / 4` | 存储时钟倍率及队列容量 |
| `memsim_response_hold` | `0` | 响应返回前额外等待的存储 tick 数 |
| `memory_backend / memsim_standard` | `memsim / hbm4` | 后端类型及存储协议模型 |
| `trace_dir` | 空字符串 | 运行日志、CSV 文件和波形文件的输出目录 |

## 修改入口

在 `user/项目/config.json` 的 `npu` 节点中设置 `clock_mhz` 和两项读取延迟。`main.cc` 把频率换算成 `device_period`，把两项延迟写入同名字段。`Master` 在程序装载前将它们传给设备库。

L0 开关、L0 容量和 ITCM、DTCM 容量由所选的 RTL 模型决定。`main.cc` 直接对照设备库核查这四项参数，不需要在 `ConfigParams` 中保存副本。

```mermaid
flowchart LR
  A["公共 StorageConfig"] --> C["ConfigParams"]
  B["NPU 时钟、读延迟、ELF、超时"] --> C
  D["resolved.json"] --> E["main.cc 填充"] --> C
  C --> F["Demo / Master"]
```

## 用默认频率换算字段

在 NPU 为 500 MHz、AXI 时钟周期为 2 ns 的配置中，`main.cc` 按下式换算时间。

```text
device_period = 1000000000 / 500 = 2000000 fs = 2 ns
axi.period_ns = 2
period = 2 × 1000000 = 2000000 fs
```

两个时钟独立设置。若 `itcm_latency_cycles=3`、`dtcm_latency_cycles=1`，500 MHz 下两种读延迟分别为 6 ns 和 2 ns。将 NPU 调到 1000 MHz 后，两种读延迟分别变为 3 ns 和 1 ns，AXI 时钟周期仍为 2 ns。

`max_ticks` 是绝对仿真时间上限，`outstanding` 是请求个数，`kernel` 是路径字符串；
不同量不能混用或省略单位。

## 结构继承怎样理解

`ConfigParams : StorageConfig` 表示在公共存储配置上再增加设备接入需要的字段。
因此访问 `p.memsim_channels` 时，它虽未在本文件逐项声明，仍来自父结构。
日常改 JSON 后，由 main.cc 覆盖这些字段；头文件初始化值不一定就是本次运行的最终值。
