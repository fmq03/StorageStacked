# config.json：这次运行选什么参数

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../../coralnpu_StorageStacked/)。
源码：[user/smoke/config.json](../../../../../coralnpu_StorageStacked/user/smoke/config.json)。

SMOKE 将一个 32 位无符号数写入外部内存，读回后加一，再写入并读回结果。`program.input` 决定输入值，`npu` 决定执行这段程序的设备配置。

## 输入与输出

在 `coralnpu_StorageStacked/user/` 下执行 `./run.sh smoke`。运行入口读取任务配置，校验各字段并填入缺省值。SDK 根据程序参数生成 `project_config.h`，仿真器读取 `resolved.json` 并加载设备程序 `program.elf`。

运行结束后，`smoke/result/运行目录/config/` 中的 `input.json` 保存校验后的输入，`resolved.json` 保存交给仿真器的配置，`npu_model.json` 记录设备库实际采用的结构和读延迟。

## 这里能改哪些参数

| 字段 | 默认值 | 含义 |
| --- | --- | --- |
| `program.type` | `"smoke"` | 任务类型；用于生成编译配置和选择结果校验器。程序源码由 Makefile 指定。 |
| `program.input` | `41` | SMOKE 的 uint32 输入；期望结果为输入加 1，按 32 位无符号数回绕。 |
| `npu.clock_mhz` | `500` | NPU 时钟频率，单位 MHz。500 MHz 对应每周期 2 ns。 |
| `npu.fetch_l0_enabled` | `false` | 取指 L0 缓存开关。设为 `true` 时，命中可直接取指，未命中时请求 ITCM 回填。 |
| `npu.fetch_l0_kib` | `1` | L0 容量，可选 1、2、4、8 KiB。每行 16 字节，分别对应 64、128、256、512 行。 |
| `npu.itcm_kib` | `8` | 指令紧耦合存储器容量，单位 KiB，与 DTCM 容量配对选择。 |
| `npu.itcm_latency_cycles` | `1` | ITCM 取指延迟，1～256 个 NPU 周期。 |
| `npu.dtcm_kib` | `32` | 数据紧耦合存储器容量，单位 KiB，与 ITCM 容量配对选择。 |
| `npu.dtcm_latency_cycles` | `1` | 核心读取 DTCM 的延迟，1～256 个 NPU 周期。DTCM 写入和程序装载不受此项影响。 |
| `axi.period_ns` | `2` | AXI 时钟周期，单位 ns；2 ns 对应 500 MHz。 |
| `axi.outstanding` | `16` | 桥接器允许同时在途的请求数；不是 GPU 线程数。 |
| `axi.burst_beats` | `4` | 一个原生 16 字节请求的 AXI INCR burst 拍数，可取 1、2、4、8、16。 |
| `axi.planes` | `2` | AoU 链路资源 plane 数量；不是 LLM 内存区域数或 MEMSIM 通道数。 |
| `axi.stalls` | `true` | 启用可重复的等待/背压，检查 AXI 握手和通道独立性。 |
| `axi.replay` | `false` | 开启后注入可重复的物理 flit 错误，运行链路重传检查。 |
| `ucie.lanes` | `16` | UCIe lane 数量；属于链路构建参数。 |
| `ucie.rate_gtps` | `24` | 每条 lane 的符号速率，单位 GT/s。 |
| `ucie.bits_per_symbol` | `1` | 每个符号承载的位数；与 lane 数和速率共同决定带宽。 |
| `ucie.tat_ns` | `40` | 链路周转时延参数，单位 ns。 |
| `memsim.channels` | `2` | 存储模型的通道数；与 CPU/GPU 核数独立。 |
| `memsim.scale` | `1` | 存储模型原生时钟周期的倍率；数值增大表示存储时钟变慢。 |
| `memsim.queue` | `4` | 存储入口、控制器与返回队列使用的容量参数。 |
| `memsim.slots` | `8` | 存储后端允许在途的 AXI burst 数量。 |
| `memsim.response_hold` | `0` | 额外保持存储响应的时长，单位为存储时钟 tick，用于压力测试。 |
| `memsim.standard` | `"hbm4"` | 存储协议模型，可选 hbm3、hbm4、lpddr5、lpddr6。 |
| `simulation.max_ticks` | `20000000000000` | 仿真超时上限，单位 fs；当前值相当于 20 ms 仿真时间。 |

## 修改后怎样生效

运行入口按 L0 开关、启用时的 L0 容量以及 ITCM、DTCM 容量选择 RTL 模型。首次使用某个组合时，运行入口会构建相应的设备库。L0 关闭时，输入配置仍保留所选容量，`npu_model.json` 中的 `fetch_l0_kib` 为 0。

两个读端口的延迟在装载 ELF 前分别设置。仅调整读取周期数可复用同一 RTL 模型。设置为 N 周期时，端口先等待 N − 1 拍，再用 1 拍完成同步读取。以 500 MHz 为例，设为 3 周期时，这段读取用时 6 ns。

SMOKE 的输入、输出分别位于 `0x90000000` 和 `0x90010000`，这两处读写都走外部 AXI。调整 DTCM 读延迟不会直接改变这四笔外部事务的读写时序。要测量 DTCM 延迟对内核耗时的影响，可用 [TinyLLM](../llm/config.json.md) 比较相同输入下的完成周期数。

```mermaid
flowchart LR
  A["config.json：用户选择"] --> B["input.json：本次快照"]
  B --> C["project_config.h：编译输入"]
  B --> D["resolved.json：时钟与读延迟"]
  B --> H["L0 与 TCM 容量选择 RTL 模型"] --> F
  C --> E["用户程序"]
  D --> F["仿真平台"]
  E --> F --> G["实际数据与校验报告"]
```

## 第一次修改，先改哪一项

SMOKE 先改 `program.input`：41 改为 100，预期输出随之由 42 改为 101。先保留时钟、链路和内存设置。

建议复制当前完整配置为 `experiment.json`，放在同一个任务目录。
在原项目 `user/` 执行 `./run.sh smoke --config experiment.json`，
运行完毕后，在结果目录的 `config/input.json` 中核对输入。

## 这些参数分别控制什么

| 一组参数 | 控制的事情 | 改后怎样核对 |
|---|---|---|
| `program` | 本次做什么、输入是什么 | 生成配置、实际数值与任务摘要 |
| `npu` | 时钟、L0、TCM 容量及读延迟 | `config/config.json`、`build/rtl.json`、`config/npu_model.json` |
| `axi` | 桥接容量、时钟和握手等待 | 实际 AXI 波形与 protocol_summary |
| `ucie` | 链路宽度、速率和周转预算 | ucie_config.json 中实际编译值 |
| `memsim` | 内存标准、队列、通道和时间步长 | memsim_config.json |
| `simulation` | 模型最多推进多长时间 | completion 和是否超时 |

## 参数取值限制

- `npu` 中必须填写 `clock_mhz`，其余六项省略时按表中默认值处理。时钟频率取 1～10000 MHz 的整数，周期必须能用整数 fs 表示。
- `fetch_l0_enabled` 只接受布尔值。`fetch_l0_kib` 必须是整数 1、2、4 或 8，关闭缓存用 `false`，容量不能填 0。
- ITCM 和 DTCM 按顺序可选 8/32、512/512、1024/1024 KiB。两项读延迟独立设置，只接受 1～256 的整数。
- AXI 周期为 1～1000 ns 的整数，在途容量为 1～128，planes 为 1～4。
- 内存 channels/scale/queue 为 1～1024，slots 为 1～1023；底层模型还会检查具体组合。
- `program.input` 必须为 0～4294967295 的整数。输入最大值时，按 32 位无符号数回绕，期望结果为 0。

字段检查见 [configure.py](../../../../../coralnpu_StorageStacked/coralnpu/runtime/configure.py)，模型选择见 [rtl_build.py](../../../../../coralnpu_StorageStacked/coralnpu/runtime/rtl_build.py)。
