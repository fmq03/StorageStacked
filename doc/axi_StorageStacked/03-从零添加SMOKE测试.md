# 从零添加 SMOKE：操作步骤

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/`](../../axi_StorageStacked/)。

[返回文档目录](README.md)。

本篇说明如何在现有 AXI 存储链路上增加 SMOKE 专项检查。通用 `run` 入口执行读写，专项脚本核对固定场景的预期结果。
项目已包含文中的示例；阅读时可对照现有文件，无需重复创建。若只需更换读写输入，直接使用通用入口即可。

## 第 1 步：准备并构建项目

```bash
# 在 axi_StorageStacked 仓库根目录执行
./run.sh setup
./run.sh build
```

如需调整构建设置，可使用以下选项；默认配置可直接运行 SMOKE：

| 参数                       | 默认值  | 修改方式／用途                                                                         |
| -------------------------- | ------- | -------------------------------------------------------------------------------------- |
| `BUILD_JOBS`             | 12      | `BUILD_JOBS=4 ./run.sh build`：限制编译并行数                                        |
| `CMAKE_BUILD_TYPE`       | Release | `./run.sh build -DCMAKE_BUILD_TYPE=Debug`：调试构建                                  |
| `STORAGE_BUILD_CLI`      | ON      | `./run.sh build -DSTORAGE_BUILD_CLI=ON`：构建独立运行器；运行 SMOKE 必须开启 |
| `STORAGE_MEMSIM_LIBRARY` | 空      | 留空时根据本项目源码构建；填写已有内存库的绝对路径时使用外部库。完整 test 使用默认的本地构建 |

## 第 2 步：配置项目并添加测试输入

新建 [examples/smoke.json](../../axi_StorageStacked/examples/smoke.json)。顶层 `config` 用于配置本次存储系统，
`transactions` 用于配置测试访问；没有会被自动读取的全局 architecture.json。省略的 config 字段使用下表中的默认值。

### 2.1 项目运行参数：填写在 config 中

| 类别     | 参数                      | 默认值           | 作用和范围                                              |
| -------- | ------------------------- | ---------------- | ------------------------------------------------------- |
| 地址窗口 | `base`                  | `2415919104`   | 起始地址，即 `0x90000000`；范围为 0～2^64−1                      |
| 地址窗口 | `size`                  | `805306368`    | 窗口大小，即 768 MiB；范围为 1～2^64−1                      |
| AXI 时钟 | `period_fs`             | `2000000`      | 时钟周期，默认 2 ns；范围为 2～10^9 fs，且必须为偶数                 |
| AXI 反压 | `response_stall_cycles` | `3`            | 主设备观察到 B/R 有效后额外等待的 AXI 周期数；范围为 0～100000 |
| 仿真限制 | `max_ticks`             | `200000000000` | 全局仿真时间上限，默认 200 μs；范围为 1～10^15 fs             |
| 链路资源 | `planes`                | `2`            | AoU 资源平面数；范围为 1～4                                    |
| 链路重放 | `replay`                | `false`        | 是否启用链路错误注入和重放检查；布尔值                  |
| 内存标准 | `standard`              | `hbm4`         | 可选值：hbm3、hbm4、lpddr5、lpddr6                         |
| 内存通道 | `channels`              | `2`            | 内存通道数；范围为 1～64                                       |
| 内存时序 | `scale`                 | `1`            | 内存时间倍率；范围为 1～1024，不改变 AXI 时钟                  |
| 内存队列 | `queue`                 | `4`            | 原生内存队列深度；范围为 1～1024                               |
| 在途容量 | `slots`                 | `8`            | 内存桥可同时持有的 burst 槽位数；范围为 1～1023                  |
| 返回延迟 | `response_hold`         | `0`            | 内存完成后额外等待的内存周期数；范围为 0～1000000              |

要求 `base+size <= 2^64−1`，且窗口大小不得超过所选原生内存的容量。
以上范围是文件入口的检查范围，具体参数组合仍需通过运行验收；默认 SMOKE 使用 HBM4。
修改 JSON 参数后，改动会在下一次运行时生效，无需重新编译。

### 2.2 本次访问参数：填写在 transactions 中

| 参数                  | 填写内容                                                 |
| --------------------- | -------------------------------------------------------- |
| `command`           | 必填，read 或 write                                      |
| `address`           | 必填，十进制字节地址；按每拍大小对齐，burst 不跨越 4 KiB 边界   |
| `id`                | 事务 ID，1～1023，默认 1                                 |
| `size`              | 每拍字节数的 log2，范围为 0～5；默认值为 5，即 32 字节              |
| `beats`             | 拍数，范围为 1～256；读操作默认 1，写操作默认等于 data 数组长度             |
| `data`              | 写入数据，每拍对应一个十六进制字节串                           |
| `strobe`            | 写字节掩码，每拍对应一个整数；省略时表示该拍所有字节均有效       |
| `expected`          | 读回期望值，每拍对应一个字节串；可选，仅用于检查               |
| `expected_response` | 期望响应码，默认 0（OKAY）；访问窗口外地址时可指定为 3（DECERR） |

按顺序安排六笔事务：

1. 从 `0x90000000` 起读取 64 字节，预期数据全为零。
2. 向同一区域写入 `00..3f`，分两拍写入，每拍 32 字节。
3. 读回这 64 字节，预期结果与写入数据一致。
4. 向 `0x9000001c` 写入 `aabbccdd`，设置 `strobe=5`，只更新两个字节。
5. 再次读取 64 字节，确认只有指定的两个字节发生变化。
6. 从 `0x9000001c` 读取 4 字节，预期结果为 `aa1dcc1f`。

完整输入示例直接查看 [smoke.json](../../axi_StorageStacked/examples/smoke.json)。

### 2.3 其他模块的参数到哪里改

| 模块／参数                 | 当前默认值或配置位置                                                   | 使用方法                                                  |
| -------------------------- | ---------------------------------------------------------------------- | --------------------------------------------------------- |
| AXI 总线宽度               | 数据 256 位、地址 64 位、ID 信号 16 位；`storage_axi/axi_signals.hh` | 编译期接口，修改时需同步调整协议和适配代码，并重新构建                |
| 全局时间分辨率             | 1 fs；`examples/axi_storage.cc`                                      | 接口要求，保持该值                                        |
| UCIe lane 数               | `AOU_LINK_LANES=16`                                                  | 在下方的 link_config.h 中调整编译配置，重新构建后验收             |
| UCIe 每 lane 符号率        | `AOU_LINK_RATE_GTPS=24.0` GT/s                                       | 同上                                                      |
| UCIe 调制                  | `AOU_LINK_BITS_PER_SYMBOL=1`，即 NRZ；2 为 PAM4                      | 同上                                                      |
| 信用返回时间预算           | `AOU_LINK_TAT_NS=40.0` ns                                            | 同上                                                      |
| 重放注入概率               | replay=false 时为 0，true 时为 0.02；`storage_axi/aou_backend.cc`    | 当前 JSON 只有开关；如需改变概率，须修改源码并重新构建              |
| 原生内存组织／时序         | `config/memory/hbm.cfg`、`lpddr.cfg` 中的 organization、dram.timing  | 用于 mem_sim 独立实验，包含层数、bank、行列、数据率和时序 |
| 原生控制器／PHY            | 同一 cfg 中的 controller、phy、refresh 等部分                         | 用于独立实验，包含调度、队列、地址映射、PHY 延迟和刷新    |
| 存储后端／可靠性／功耗／热 | 同一 cfg 中的 storage、reliability、power、thermal 等部分              | 用于独立实验，具体字段和默认值见模板                    |

链路编译配置见 [link_config.h](../../axi_StorageStacked/axi2flit/systemc/include/link_config.h)；
原生内存模板见 [hbm.cfg](../../axi_StorageStacked/config/memory/hbm.cfg)、[lpddr.cfg](../../axi_StorageStacked/config/memory/lpddr.cfg)，
完整字段见 [cfg 指南](mem_sim/文档/cfg指南.md)。
**AXI 在线链路不读取这些 cfg**；它通过 [online.cpp](../../axi_StorageStacked/mem_sim/integration/online.cpp)，使用内置标准和
上述 JSON 参数创建内存。若要让更多原生参数影响 AXI 链路，需扩展配置传递并重新构建，单独修改 cfg 不会生效。

## 第 3 步：先用通用入口验证输入

```bash
./run.sh run --input examples/smoke.json
```

查看终端显示的结果目录，确认 `summary.json` 中的 `passed` 为 `true`。

进行参数实验时，复制输入文件并修改副本中的 `config`：

```bash
cp examples/smoke.json examples/my_smoke.json
./run.sh run --input examples/my_smoke.json
# 也可以临时覆盖内存倍率，不改 JSON：
./run.sh run --input examples/my_smoke.json --scale 4
```

`--input` 用于选择输入文件，`--output` 用于指定新的结果目录。`--scale` 和 `--replay` 用于覆盖本次运行的配置。
重放验证建议使用完整 test 的长序列；六笔事务的短输入不一定会实际触发重放。
专用 `./run.sh smoke` 只支持 `--output`，使用固定向量和覆盖计数；自定义参数用通用 run 验证。

## 第 4 步：添加 SMOKE 检查脚本

新建 [scripts/smoke.py](../../axi_StorageStacked/scripts/smoke.py)，完成以下工作：

1. 读取 `examples/smoke.json`。
2. 调用现有 `scripts/run.py` 中的 `run_case()`，执行实际仿真和链路检查。
3. 检查六笔事务的读回数据、掩码和反压；握手次数应为 AW=2、W=3、B=2、AR=4、R=7。
4. 检查 10 个内存子请求是否全部完成，确认 RD=7、WR=3，且命令和 DFI 错误均为零。
5. 写出 `smoke_summary.json`，并在 `summary.json` 中标记 `smoke_passed`。
6. 如有检查失败，将两个摘要中的 `passed` 都设为 `false`，并以非零状态退出。

复用现有脚本的实现，并保留“结果目录不能覆盖”和“不能关闭 Python 断言”这两项检查。

## 第 5 步：添加统一命令

修改 [run.sh](../../axi_StorageStacked/run.sh)：

- 将 `run|test` 分支扩展为 `run|test|smoke`，沿用现有的 Python 脚本转发逻辑。
- 在帮助信息中加入 `smoke`。

## 第 6 步：接入完整回归

修改 [scripts/test.py](../../axi_StorageStacked/scripts/test.py)：

- 导入 `from smoke import run_smoke`。
- 将 `cases = {}` 改为 `cases = {'smoke': run_smoke(output/'smoke')}`。
- 保留原有场景和汇总逻辑。

## 第 7 步：运行 SMOKE 并查看输出

```bash
./run.sh smoke
```

在终端显示的新结果目录中查看：

- `input.json`：本次实际输入。
- `responses.json`：实际读回的数据、响应状态和完成时间。
- `smoke_summary.json`：SMOKE 覆盖情况和检查结果。
- `summary.json`：整个运行的验收结果。

核对参数是否生效：查看 `input.json.config` 中的完整输入，以及 `memsim_config.json` 中的实际内存标准、
通道数、周期、队列和窗口；AXI 时钟周期见 `protocol_summary.json.period_ticks`，单位为 fs。

要求两个摘要中的 `passed` 都为 `true`，并且 `summary.json` 中的 `smoke_passed` 为 `true`。
最后一笔读操作的结果应为 `aa1dcc1f`。

## 第 8 步：检查失败情况并运行回归

使用输入副本故意修改读回期望值，确认检查会失败；再将部分写入改为全写并调整相应期望值，确认 SMOKE 仍会因缺少掩码覆盖而失败。

```bash
./run.sh test
```

确认总摘要以及包括 SMOKE 在内的八个场景全部通过。
上述命令默认会创建新结果目录；如指定 `--output`，也必须使用尚不存在的目录。

字段详情见 [输入说明](INPUTS.md) 和 [输出说明](OUTPUTS.md)。

## 日常新增输入与开发专项检查的区别

如果只是想试用自己的地址、数据或内存参数，可将 `examples/smoke.json` 复制为新文件，
再执行 `./run.sh run --input 新文件`。无需重新添加 `scripts/smoke.py` 或修改 `run.sh`；
第 4～6 步介绍的是如何接入固定 SMOKE 功能，该功能目前已经存在。

| 你的目标 | 需要改哪些内容 |
|---|---|
| 多写几拍，读回来验证 | 新 JSON 的 `transactions` 与读回期望 |
| 观察慢内存或更长等待 | 新 JSON 的 `config` |
| 固定检查新的协议场景 | 输入向量、专项检查脚本、测试入口及结果说明 |
| 接入自己的 AXI 主设备 | SystemC 信号连接和驱动 |

专项检查应能识别并拒绝“不完整但表面成功”的输入。
原 SMOKE 要求实际发生部分字节写入。如果将掩码改为全写，并相应修改 expected，
通用读写仍可能正确，但“未使能字节保持原值”这一要求就没有得到覆盖，专项检查应当失败。

先跑通最小输入的步骤见 [独立负载入门](01-环境配置与独立负载入门.md)。
