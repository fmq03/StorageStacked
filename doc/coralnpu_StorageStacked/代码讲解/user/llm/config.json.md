# config.json：这次运行选什么参数

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../../coralnpu_StorageStacked/)。
源码：[user/llm/config.json](../../../../../coralnpu_StorageStacked/user/llm/config.json)。

TinyLLM 根据 `program` 选择提示词、生成长度和 KV 缓存策略。`npu` 决定芯片如何取指及访问片上数据。比较硬件配置时，保持输入和生成策略一致。

## 输入与输出

在 `coralnpu_StorageStacked/user/` 下执行 `./run.sh llm`。运行入口读取任务配置，校验各字段并填入缺省值。SDK 根据程序参数生成 `project_config.h`，仿真器读取 `resolved.json` 并加载设备程序 `program.elf`。

运行结束后，`llm/result/运行目录/config/` 中的 `input.json` 保存校验后的输入，`resolved.json` 保存交给仿真器的配置，`npu_model.json` 记录设备库实际采用的结构和读延迟。

## 这里能改哪些参数

| 字段 | 默认值 | 含义 |
| --- | --- | --- |
| `program.type` | `"tiny_llm"` | 任务类型，用于生成编译配置并选择结果校验器；具体编译哪个程序由 Makefile 指定。 |
| `program.prompt` | `"red "` | 输入文本。`red` 后有一个空格，共 4 个字符；每个字符都必须在模型词表中。 |
| `program.generated_tokens` | `3` | 要生成的新 token 数量，不包括 prompt 中已有的字符。 |
| `program.kv_cache` | `true` | 是否复用前面位置的 K/V；关闭时，每轮都会按完整前缀重新计算。 |
| `npu.clock_mhz` | `500` | NPU 时钟频率，单位 MHz。500 MHz 对应每周期 2 ns。 |
| `npu.fetch_l0_enabled` | `false` | 取指 L0 缓存开关。设为 `true` 时，命中可直接取指，未命中时请求 ITCM 回填。 |
| `npu.fetch_l0_kib` | `1` | L0 容量，可选 1、2、4、8 KiB。每行 16 字节，分别对应 64、128、256、512 行。 |
| `npu.itcm_kib` | `8` | 指令紧耦合存储器容量，单位 KiB，与 DTCM 容量配对选择。 |
| `npu.itcm_latency_cycles` | `1` | ITCM 取指延迟，1～256 个 NPU 周期。 |
| `npu.dtcm_kib` | `32` | 数据紧耦合存储器容量，单位 KiB，与 ITCM 容量配对选择。 |
| `npu.dtcm_latency_cycles` | `1` | 核心读取 DTCM 的延迟，1～256 个 NPU 周期。DTCM 写入和程序装载不受此项影响。 |
| `axi.period_ns` | `2` | AXI 时钟周期，单位 ns；2 ns 对应 500 MHz。 |
| `axi.outstanding` | `16` | 桥接器允许同时未完成的请求数，与 GPU 线程数无关。 |
| `axi.burst_beats` | `4` | 每个原生 16 字节请求拆分后的 AXI INCR burst 拍数，可设为 1、2、4、8 或 16。 |
| `axi.planes` | `2` | AoU 链路资源 plane 的数量，不代表 LLM 内存区域数或 MEMSIM 通道数。 |
| `axi.stalls` | `true` | 启用可重复的等待和反压，用于检查 AXI 握手及通道独立性。 |
| `axi.replay` | `false` | 开启后会注入可重复的物理 flit 错误，并检查链路重传。 |
| `ucie.lanes` | `16` | UCIe lane 数量；属于链路构建参数。 |
| `ucie.rate_gtps` | `24` | 每条 lane 的符号速率，单位 GT/s。 |
| `ucie.bits_per_symbol` | `1` | 每个符号承载的位数；与 lane 数和速率共同决定带宽。 |
| `ucie.tat_ns` | `40` | 链路周转时延参数，单位 ns。 |
| `memsim.channels` | `2` | 存储模型的通道数；与 CPU/GPU 核数独立。 |
| `memsim.scale` | `1` | 存储模型原生时钟周期的倍率；数值增大表示存储时钟变慢。 |
| `memsim.queue` | `4` | 用于设置存储入口、控制器和返回队列的容量。 |
| `memsim.slots` | `8` | 存储后端允许在途的 AXI burst 数量。 |
| `memsim.response_hold` | `0` | 存储完成后延迟返回响应的时长，单位为存储时钟 tick，用于压力测试。 |
| `memsim.standard` | `"hbm4"` | 存储协议模型，可选 hbm3、hbm4、lpddr5、lpddr6。 |
| `simulation.max_ticks` | `20000000000000` | 仿真超时上限，单位 fs；当前值相当于 20 ms 仿真时间。 |

## 修改后怎样生效

运行入口按 L0 开关、启用时的 L0 容量以及 ITCM、DTCM 容量选择 RTL 模型。首次使用某个组合时，运行入口会构建相应的设备库。L0 关闭时，输入配置仍保留所选容量，`npu_model.json` 中的 `fetch_l0_kib` 为 0。

两个读端口的延迟在装载 ELF 前分别设置。仅调整读取周期数可复用同一 RTL 模型。设置为 N 周期时，端口先等待 N − 1 拍，再用 1 拍完成同步读取。以 500 MHz 为例，设为 3 周期时，这段读取用时 6 ns。

例如比较 L0 容量时，将 `fetch_l0_enabled` 设为 `true`，将 ITCM 和 DTCM 容量都设为 512 KiB，读取延迟分别设为 3 和 1 周期。只改变 `fetch_l0_kib`，先核对每组都生成 `blu`，再比较 `summary.json` 中的 `completion.cycles`。

## 本例的模型输入

模型结构和权重来自 `src/tinyllm.h`。`program` 控制 prompt、生成长度和 KV 复用方式。
`"red "` 包括末尾空格；生成长度为 3。生成长度支持 1..8，且
`prompt 长度 + 生成长度 - 1` 不能超过模型的 16 个上下文位置。
修改模型维度需要同时调整头文件、权重布局和计算代码，不能仅在 JSON 中新增一个同名字段。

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

LLM 先保持 `prompt="red "` 和生成 3 个字符，只把 `kv_cache` 改为 false。预期生成相同的 `blu`，处理的位置次数由 6 增至 15。

建议复制当前完整配置为 `experiment.json`，放在同一个任务目录。
在原项目 `user/` 执行 `./run.sh llm --config experiment.json`，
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
- `program.generated_tokens` 取 1～8 的整数。编译时还会检查 prompt 中的字符是否属于模型词表。

字段检查见 [configure.py](../../../../../coralnpu_StorageStacked/coralnpu/runtime/configure.py)，模型选择见 [rtl_build.py](../../../../../coralnpu_StorageStacked/coralnpu/runtime/rtl_build.py)。
