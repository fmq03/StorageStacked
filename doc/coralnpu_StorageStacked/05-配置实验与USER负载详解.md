# 改配置、运行程序和看结果

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../coralnpu_StorageStacked/)。

[返回文档目录](README.md)。

先用 SMOKE 确认输入如何传入程序，再用 TinyLLM 比较 KV cache、取指 L0 容量和片上存储读取延迟对执行时间的影响。
开始前，请按[环境配置说明](01-用户环境配置说明.md)完成平台构建。命令中的 `user` 是实际目录名，统一使用小写。

## 1. 三类文件各做什么

| 类型 | 例子 | 谁使用 |
|---|---|---|
| 用户输入 | `user/smoke/config.json` | 运行入口读取，用来选择本次任务与平台参数 |
| 用户源码 | `smoke.cpp` | 编译器把它们变成设备能执行的程序 |
| 本次结果 | `user/smoke/result/某次运行/` | 保存输入配置的副本、二进制、日志、实际输出和检查结果 |

JSON 用来设置本次运行参数，源码则定义具体的计算过程。
修改 `program.type` 会改变编译配置与校验约定，实际编译哪份源码由 `src/Makefile` 决定。

## 2. 第一次运行，先保留默认配置

以下命令从本项目仓库根目录开始：

```bash
cd user
./run.sh smoke --output result/baseline-01
cat smoke/result/baseline-01/report.md
cat smoke/result/baseline-01/summary.json
```

新输出目录必须尚不存在。终端的三阶段分别是：

1. **编译**：把 C++ 源码和本次输入编译成程序，必要时构建对应平台。
2. **仿真**：执行程序，记录计算、读写和返回数据。
3. **校验**：检查实际输出，还要检查 AXI、UCIe 和内存模型中的传输是否一致。

仿真结束后还要等待校验完成。`completion.json` 只记录设备是否结束。
最后的 `summary.json.passed=true` 才是整次运行通过。

## 3. 改输入 41 → 100，预期输出 42 → 101

下面仍在 `user/`；复制配置，保留原文件以便比较：

```bash
cp smoke/config.json smoke/input100.json
python3 - <<'PY'
import json
from pathlib import Path
p = Path('smoke/input100.json')
c = json.loads(p.read_text())
c['program']['input'] = 100
p.write_text(json.dumps(c, indent=2) + '\n')
PY
python3 -m json.tool smoke/input100.json
./run.sh smoke --config input100.json --output result/input100-01
cat smoke/result/input100-01/checks/smoke_summary.json
```

`python3 -m json.tool` 只检查 JSON 语法；字段范围、平台限制和实际运算仍由运行入口检查。
本例预期输出是 101。也可以使用 `4294967295`：它是 32 位无符号数最大值，
加一按 32 位回绕为 0。JSON 中写十进制数，不要写 `0xffffffff`。

### 命令路径逐字解释

`./run.sh smoke --config input100.json --output result/input100-01` 中：

| 部分 | 含义 |
|---|---|
| `smoke` | 选择 `user/smoke/`，不是寻找名叫 smoke 的系统命令 |
| `input100.json` | 相对于所选项目，实际是 `user/smoke/input100.json` |
| `result/input100-01` | 相对于所选项目，实际是 `user/smoke/result/input100-01/` |

把 `--config` 写成 `smoke/input100.json` 会多拼一层 smoke。
绝对路径、越出项目目录的路径、已有结果目录都会被拒绝。
省略 `--output` 时会新建带时间戳的目录，适合重复试验。

## 4. 改过的配置怎样进入程序

```mermaid
flowchart TD
    C["项目 config.json"] --> S["检查并保存 input.json"]
    S --> H["生成 project_config.h"]
    H --> B["与 src 中的程序一起编译"]
    S --> M["L0 开关与容量、TCM 容量 → 选择设备库"]
    S --> R["resolved.json：时钟、读延迟和链路参数"]
    M --> X["仿真器执行程序"]
    B --> X
    R --> X
    X --> A["实际输出和链路记录"]
    A --> V["独立校验"]
    V --> O["summary.json 与 report.md"]
```

例如 `program.input=100` 会变为 `SMOKE_INPUT` 编译常量。
`memsim.scale` 则进入内存模型配置。一次运行已经保存 `input.json` 后，
你再改原配置，不会改变这次已经固定的输入；下一次运行才会读新文件。

`project_config.h` 由构建器在内部编译目录生成。CoralNPU 在 `coralnpu/sdk/staging/` 生成它，该目录会被下一次应用编译替换。
日常修改用户配置或源码，不要修改自动生成的头文件。

## 5. 改了什么，需要重新编译

| 修改位置 | 操作与影响 |
|---|---|
| `program` 输入、prompt、生成长度 | 重新运行项目，入口重新编译本次程序 |
| `src/` 源文件或 Makefile | 重新运行项目，用新结果目录保留本次产物 |
| `npu.fetch_l0_enabled`、`npu.fetch_l0_kib` | 运行入口按生效的容量选择 RTL，首次使用时自动构建。L0 关闭时只保留输入值 |
| `npu.itcm_kib`、`npu.dtcm_kib` | 按容量组合选择设备库，并用对应的地址布局编译、链接程序 |
| `npu.itcm_latency_cycles`、`npu.dtcm_latency_cycles` | 保持容量和 L0 开关不变即可复用同一 RTL，在启动时设置两个读端口 |
| 时钟、AXI 队列、内存倍率等运行参数 | 重新运行项目，核对结果目录中的输入与实际配置 |
| `ucie` 参数 | 重新运行项目，入口会处理对应的链路编译配置 |
| CoralNPU RTL 或 native 设备接口源码 | 回仓库根目录重新执行 `./build.sh` |
| `integration/` 或公共 AXI/内存源码、仓库位置 | 回仓库根目录执行 `./build.sh`，再运行和验收 |

平台就绪检查不保证发现任意源码编辑。主动修改平台代码后，使用根目录构建入口。
`--jobs` 只控制现实机器编译并行度。设备时钟由 JSON 的 `npu.clock_mhz` 控制。

## 6. 用相同程序比较正常内存和慢内存

仍在 `user/`，先复制原配置：

```bash
cp smoke/config.json smoke/slow.json
python3 - <<'PY'
import json
from pathlib import Path
p = Path('smoke/slow.json')
c = json.loads(p.read_text())
c['memsim']['scale'] = 4
p.write_text(json.dumps(c, indent=2) + '\n')
PY
./run.sh smoke --config config.json --output result/normal-01
./run.sh smoke --config slow.json --output result/slow-01
```

先核对两次都通过，输入相同、输出相同，再比较时间。
`scale=4` 改变内存模型的步长；处理器、AXI、链路和软件初始化仍有各自开销，
整次运行的时间不一定恰好乘四。

| 配置 | 可以怎样理解 | 到哪里核对 |
|---|---|---|
| `axi.outstanding` | 桥里最多允许多少笔请求尚未完成 | `protocol_summary.json` 的实际在途统计 |
| `memsim.slots` | 内存桥最多同时接住多少个 AXI burst | 输入及实际配置、内存桥记录 |
| `memsim.queue` | 内存侧排队容量 | `memsim_config.json` 的 `queue_depth` |
| `memsim.channels` | 内存模型的通道数量 | `memsim_config.json` 的 `channels` |
| `memsim.scale` | 内存周期放大多少倍 | `memsim_config.json` 的 `timing_scale` |
| `memsim.response_hold` | 内存完成后再等多少个内存周期才交回 | 内存桥的完成与响应时间 |
| `axi.stalls` | 是否主动插入握手停顿来检查等待行为 | VCD 中的 `VALID=1, READY=0` |
| `axi.replay` | 是否注入链路错误以检查重传 | 链路检查结果中的实际重放记录 |

“允许 16 笔在途”描述的是容量上限，并不表示短程序一定会同时发出 16 笔请求。
队列、槽位和通道控制不同环节，调大某一项不保证一定更快。

## 7. 时间和容量的单位

| 写法 | 换算 |
|---|---|
| `1 byte` | 8 bit |
| `AXI256` | 总线每拍有 32 个字节位置；窄访问可以只使用其中一部分 |
| `1 KiB / 1 MiB` | 1024 字节 / 1048576 字节 |
| `500 MHz` | 一个周期 2 ns |
| `1000 MHz` | 一个周期 1 ns |
| `1 ns` | 1000000 fs |
| `20000000000000 fs` | 20 ms 的模拟时间 |

`simulation.max_ticks` 限制模型中的时间，不是你等了多少秒。
仿真 20 ms 可能在现实机器上计算很久；终端等待时长不能直接当成设备性能。
比较周期时先确认属于 CPU、GPU/NPU、AXI 还是内存，各自周期可能不同。

## 8. TinyLLM 的计算量与访存时间

`program.kv_cache` 决定程序是否重复计算前缀。取指 L0、ITCM 和 DTCM 决定处理器从哪里取指、读取片上数据需要等多久。下面的实验分别改变一项设置，输入均为 `"red "`，生成 3 个字符。命令在 `user/` 目录执行。

### 8.1 比较 KV cache 开关

LLM 每次预测一个字符。`"red "` 的末尾空格也算一个字符，
因此输入长度为 4，`generated_tokens=3` 表示再生成 3 个字符。

```bash
cp llm/config.json llm/no_cache.json
python3 - <<'PY'
import json
from pathlib import Path
p = Path('llm/no_cache.json')
c = json.loads(p.read_text())
c['program']['kv_cache'] = False
p.write_text(json.dumps(c, indent=2) + '\n')
PY
./run.sh llm --output result/cache-on-01
./run.sh llm --config no_cache.json --output result/cache-off-01
```

KV cache 保存前面位置计算出的 K 和 V，后面可以继续使用。
默认输入下，打开时处理位置数为 `4+1+1=6`，关闭时为 `4+5+6=15`。
两次都应生成 `blu`；还要检查数值参考与完整链路，不能只比较文本。

模型允许的字符、内存布局和输出字段详见 [LLM 说明](03-LLM简要说明.md)。
这个小模型用于观察计算和存储过程。中文或任意英文句子中可能含有词表之外的字符。

### 8.2 设置取指缓存和片上存储器

保持 `program.kv_cache=true`。将 [llm/config.json](../../coralnpu_StorageStacked/user/llm/config.json) 中 `npu` 对象的值设为下列内容，其余配置组保持不变。

```json
{
  "clock_mhz": 500,
  "fetch_l0_enabled": true,
  "fetch_l0_kib": 4,
  "itcm_kib": 512,
  "itcm_latency_cycles": 3,
  "dtcm_kib": 512,
  "dtcm_latency_cycles": 1
}
```

```bash
./run.sh llm --output result/l0-4k-i3-d1
cat llm/result/l0-4k-i3-d1/config/npu_model.json
cat llm/result/l0-4k-i3-d1/report.md
```

这组配置使用 4 KiB 取指 L0，ITCM 和 DTCM 各 512 KiB。设备在 500 MHz 下每拍用时 2 ns。L0 命中时直接提供指令，未命中时需要从 ITCM 取回一行。ITCM 读延迟为 3 拍，其中 2 拍用于等待，握手后 1 拍返回数据。总线仲裁和缓存回填还可能占用额外周期。

先确认 `summary.json` 中的 `passed` 为 `true`，生成结果为 `blu`，再用 `completion.cycles` 除以 `npu.clock_mhz` 得到内核时间（μs）。比较不同配置时，为每次运行指定不同的 `--output`，也可以省略它，让入口自动生成目录。

### 8.3 比较 L0 容量和 ITCM 取指延迟

固定 `dtcm_latency_cycles=1`。分别将 `itcm_latency_cycles` 设为 1 和 3，每组先关闭 L0 测量基准，再开启 L0，依次将 `fetch_l0_kib` 设为 1、2、4、8。关闭 L0 时，`config/npu_model.json` 中的生效容量为 0 KiB。

| 取指 L0 | ITCM 1 周期（μs） | ITCM 3 周期（μs） | 3 周期时的回填次数 |
|---|---:|---:|---:|
| 关闭 | 444.374 | 465.500 | — |
| 1 KiB | 446.750 | 450.582 | 2,179 |
| 2 KiB | 445.558 | 447.994 | 1,549 |
| 4 KiB | 444.374 | 444.374 | 238 |
| 8 KiB | 444.374 | 444.374 | 238 |

表中回填次数取自 RTL 逐拍记录的 ITCM 取指握手。关闭 L0 时，取指请求直接访问 ITCM，没有缓存回填。外部 AXI 波形记录的是片外请求，无法用它统计这些片上取指。

L0 采用直接映射，每行 16 字节，行索引为 `(地址 // 16) % 缓存行数`。以 ITCM 读取为 3 周期时的两条指令行为例，地址 `0x0D40` 和 `0x0540` 分别对应第 212 和第 84 号指令行。

| L0 容量 | 缓存行数 | 两个地址的索引 | 两个地址的回填次数 |
|---|---:|---|---|
| 2 KiB | 128 | 84、84 | 14、13 |
| 4 KiB | 256 | 212、84 | 1、1 |

在 2 KiB 的 L0 中，两个地址交替访问时会相互替换。在 4 KiB 的 L0 中，它们可以分别保留。整个程序共取回 238 个不同的指令行。在这组输入的访问顺序下，4 KiB 和 8 KiB 都没有重复回填，执行时间相同。

### 8.4 比较 DTCM 数据读取延迟

关闭 L0，将 `itcm_latency_cycles` 固定为 1，只改变 `dtcm_latency_cycles`。等待作用于 NPU 核心读取 DTCM 的请求，DTCM 写入、主机装载程序、调试访问和外部 AXI 事务不插入这段等待。

| DTCM 读取周期 | 内核周期 | 内核时间（μs） | 相对 1 周期的时间差（μs） |
|---:|---:|---:|---:|
| 1 | 222,187 | 444.374 | 0.000 |
| 2 | 226,892 | 453.784 | +9.410 |
| 3 | 231,554 | 463.108 | +18.734 |
| 4 | 236,033 | 472.066 | +27.692 |
| 8 | 259,607 | 519.214 | +74.840 |

五组都完成 5,206 次 DTCM 读取和 2,296 次写入。从 1 周期改为 3 周期，每次读多等 2 拍，读端口共多等 10,412 拍。外部请求发出的时刻也随之变化。按 `traces/npu_requests.csv` 中的请求和响应时间配对统计，4,196 笔外部事务的累计时间少了 804 拍。这些事务与 DTCM 等待在该组记录中没有重叠，其余时段合计减少 241 拍。内核净增 `10,412 − 804 − 241 = 9,367` 拍，折合 18.734 μs。

各组的输入、设备参数和检查结果见[验证说明](08-验证说明.md)。

## 9. 新建任务要准备什么

新项目最少需要完整 `config.json`、`src/Makefile` 和源码；
可以从 SMOKE 复制配置和源码开始，不必复制 `result/`。
运行入口按目录名发现项目，无需修改脚本中的项目列表。

| 程序类型 | 配置要求 | 适合什么 |
|---|---|---|
| `smoke` | `type/input` | 输入加一，并按固定方式验证 |
| `tiny_llm` | `type/prompt/generated_tokens/kv_cache` | 配合模型头文件做字符推理 |
| `custom` | `type/defines/expect` | 自己规定运算和输出字 |

例如自定义程序用 `defines` 提供 `INPUT=41`，生成的宏是 `APP_INPUT`。
`expect` 中每项指定一个 4 字节输出的地址和期望值；它只参与检查，不代替设备运算。
CoralNPU 的地址字符串应在 `0x90000000` 至 `0xbfffffff` 外部窗口内。写完后还要让设备实际读回指定输出，校验器从返回记录中检查数值。
输出地址应 4 字节对齐。这里只开放当前校验器支持的约定；
若改模型结构、浮点输出解释或复杂结果格式，还需要同步设计独立检查。

## 10. 运行失败先查哪个文件

| 失败位置或提示 | 先看什么 | 常见处理 |
|---|---|---|
| `expected fields`、字段范围错误 | 本次选择的 JSON | 保留完整字段；布尔值用 `true/false`，数字不加引号 |
| `Use a relative path` | 命令中的配置、输出路径 | 使用项目内相对路径 |
| `File exists` | `--output` 指定目录 | 换新目录，不覆盖旧运行 |
| 编译失败 | `logs/build.log` | 先看最早的编译错误，核对源码、头文件和 SDK 路径 |
| 仿真失败 | `logs/run.log`、`checks/completion.json` | 检查设备状态、超时、未完成请求和参数不一致 |
| 校验失败 | `logs/validation.log`、`logs/verification.log` | 找具体检查项，再对照实际字节、地址与波形 |
| 找不到报告 | 终端的最早错误 | 配置检查在创建目录前失败时，可能还没有报告 |
| 显示正在校验很久 | 校验日志及进程是否仍在推进 | 大波形解析需要时间，已有 completion 不代表校验结束 |

`--test` 将所选项目的默认场景运行一次，再执行相关验收；不能同时指定实验配置或输出。
从 `user/` 执行 `./run.sh smoke --test` 或 `./run.sh llm --test`；
从根目录执行一次 `./build.sh --test` 完成平台回归，SMOKE 和 LLM 的默认场景各运行一次。

## 11. 想核对实现，去看哪些源码

- 项目命令：[user/run.sh](../../coralnpu_StorageStacked/user/run.sh)。
- 字段限制：[configure.py](../../coralnpu_StorageStacked/coralnpu/runtime/configure.py)。
- 路径规则与快照：[session.py](../../coralnpu_StorageStacked/coralnpu/runtime/session.py)。
- 配置如何进入程序：[compile.py](../../coralnpu_StorageStacked/coralnpu/runtime/compile.py)。
- 选择 RTL 模型：[rtl_build.py](../../coralnpu_StorageStacked/coralnpu/runtime/rtl_build.py)。
- [取指缓存](../../coralnpu_StorageStacked/coralnpu/hdl/chisel/src/coralnpu/scalar/FetchL0Cache.scala)、[ITCM 取指时序](../../coralnpu_StorageStacked/coralnpu/hdl/chisel/src/coralnpu/scalar/SCore.scala)与 [DTCM 读端口](../../coralnpu_StorageStacked/coralnpu/hdl/chisel/src/coralnpu/CoreAxi.scala)。
- 请求怎样送入存储：[integration 说明](04-integration介绍.md)。
