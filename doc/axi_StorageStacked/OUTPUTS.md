# 项目输出：AXI 响应、结果文件与 SMOKE 验收

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/`](../../axi_StorageStacked/)。

[返回文档目录](README.md)。

本文先介绍 AXI 响应和结果文件，再说明如何根据请求记录核对数据，最后列出 SMOKE 的通过条件、历史运行结果和覆盖范围。2026-09-25 的记录保留原日期，供后续实验对照。
输入格式见[输入说明](INPUTS.md)，新增专项检查的步骤见[SMOKE 开发指南](03-从零添加SMOKE测试.md)。

## 1. 信号级输出

以下信号的方向均为 `AouBackend` → 主设备。只有对应信号的 `VALID && READY` 在 AXI 上升沿同时为 1，
才算接收一次。有效响应遇到反压时，存储侧会保持 VALID 和全部响应负载，直到握手完成。

| 输出信号 | 位宽 | 表示什么 |
|---|---:|---|
| `awready` | 1 | 可以接收一个写地址；不表示写入完成 |
| `wready` | 1 | 可以接收当前一拍写数据；不表示数据已写入内存 |
| `arready` | 1 | 可以接收一个读地址；不表示读数据已返回 |
| `bid` | 16 | 写响应对应的 AWID |
| `bresp` | 2 | 整个写 burst 的响应状态 |
| `bvalid` | 1 | 写响应有效；与 BREADY 握手后，该写事务完成 |
| `rid` | 16 | 当前读响应拍对应的 ARID |
| `rdata` | 256 | 32 个总线字节通道；窄拍根据地址低 5 位选取有效 lane |
| `rresp` | 2 | 当前读响应拍的状态 |
| `rlast` | 1 | 当前读 burst 的最后一拍标志 |
| `rvalid` | 1 | 当前读响应拍有效；最后一拍与 RREADY 握手后，该读事务完成 |

一个写 burst 返回一个 B 响应，一个读 burst 返回 AxLEN+1 个 R 响应。正常访问的响应来自在线内存完成事件，
经 UCIe 返回后，由主设备的 READY 策略决定握手时刻。

| 数值 | AXI 名称 | 本项目中的含义 |
|---:|---|---|
| 0 | OKAY | 正常完成；成功读的数据必须逐字节正确 |
| 1 | EXOKAY | 当前公开非独占接口没有此成功场景 |
| 2 | SLVERR | 内存原生失败等错误映射；窄拍非法字节使能也可能产生此状态 |
| 3 | DECERR | 整笔访问未落在 `[base, base+size)` 内；不提交原生内存子请求 |

错误响应中的数据不能作为成功访存结果使用。结构不合法的 AXI 输入可能直接触发契约失败，
因此不能假定每种错误都会返回 B/R。

`ready()` 用于查询 C++ 链路是否就绪。链路处于 Active 或 Degraded 状态时返回 true；训练失败时会报错。
它不代表某笔事务已经完成。`finish(directory)` 写出最终记录并检查在途内存请求已排空，
调用方应先等待所有 B/R 响应完成。

## 2. 独立程序直接返回的文件

### 2.1 responses.json：逐笔返回结果

此文件由 C++ `FileMaster` 在实际完成 B/R 握手后写入。数组顺序与 JSON 输入顺序一致，因为文件驱动
按顺序发起事务；这不代表任意并发主设备的全局返回顺序。

SMOKE 最后一笔读的实际记录为：

```json
{
  "command": "read",
  "id": 6,
  "address": 2415919132,
  "response": 0,
  "begin_tick_fs": 620000000,
  "end_tick_fs": 676000000,
  "data": ["aa1dcc1f"]
}
```

| 字段 | 类型／单位 | 解释 |
|---|---|---|
| `command` | 字符串 | `read` 或 `write` |
| `id` | 整数 | 原始事务 ID；C++ 驱动还会检查实际 BID/RID 是否与之相符 |
| `address` | 整数，字节地址 | 请求的 AXI 绝对地址，不是内存窗口内偏移 |
| `response` | 整数，0～3 | 写事务记录 BRESP；多拍读事务记录各拍 RRESP 的按位或结果，逐拍状态见 AXI 日志 |
| `begin_tick_fs` | 整数，fs | 文件主设备开始驱动该请求的仿真时刻，早于或等于首地址握手 |
| `end_tick_fs` | 整数，fs | B 握手或最后一拍 R 握手的仿真时刻 |
| `data` | 字符串数组 | 写为 `[]`；读每拍一个字符串，仅提取该拍有效字节，按地址递增排列 |

`end_tick_fs - begin_tick_fs` 表示文件主设备观测到的请求往返时间，其中包括 AXI 等待、链路传输、
内存调度和 B/R 反压。它不是纯 DRAM 延迟，也不是程序的实际墙钟运行时间。
`1 ns = 1000000 fs`；上述最后一笔读的往返时间为 56 ns。
`end_tick_fs` 不包括结束后的排空、统计导出和波形关闭时间。

### 2.2 这次运行保存的配置、总摘要和运行日志

| 文件 | 产生者 | 用途 |
|---|---|---|
| `input.json` | Python 入口 | 补齐默认值、检查格式并标准化后的完整输入，可作为重跑输入 |
| `config.json` | Python 入口 | 包含 `runtime="standalone-axi"` 和 `axi` 配置对象，供链路和内存审计使用 |
| `summary.json` | 通用运行器；SMOKE 最后补充字段 | 包含 `passed`、版本、事务数、末笔完成时间、检查项和波形审计摘要；SMOKE 还会记录 `smoke_passed` 与报告名 |
| `smoke_summary.json` | 新增 SMOKE 入口 | 固定场景覆盖结果、通道计数、回读字节、掩码映射、原生访存数量 |
| `run.log` | 仿真程序和检查器的 stdout/stderr | 仿真异常、断言失败和各层审计输出 |

通用运行器先写入 `passed:false`，等所有检查通过后再将其改为 true。如果 SMOKE 的仿真、数据检查或覆盖检查失败，
运行器会将两个摘要中的通过标志都设为 false，并以非零状态退出。如果在创建目录前就发生错误（例如目录已存在或 Python 断言已禁用），
则不会在该目录写入文件。进程被外部终止时也可能缺少最终文件，因此不能仅凭残留文件或部分字段为 true 就判定 SMOKE 通过。

## 3. 证据文件：从 AXI 到实际内存

以下文件由 `./run.sh run` 或 `./run.sh smoke` 运行生成。直接集成 C++ 的调用方需要
自行注册 monitor/trace 并调用相应检查器，不能假定这些文件都会自动生成。

### 3.1 AXI 波形与握手

| 文件 | 内容与读法 |
|---|---|
| `axi_wave.vcd` | 外部 ACLK/ARESETn、五个通道的信号及 AXI2Flit/UCIe 内部信号；时间单位为 1 fs |
| `axi_events.csv` | 外部监视器记录每次握手：`tick,cycle,channel,id,address,len,size,data,strb,last,resp` |
| `protocol_summary.json` | 总线宽度、每秒 tick 数、AXI 周期、各通道握手次数和反压采样沿数 |
| `aou_events.csv` | 公共桥接内部的 AW/W/B/AR/R 和 TX/RX 事件，可与外部采样对照 |
| `axi256_handshakes.csv` | 检查器从波形恢复的 256 位握手及十六进制负载 |
| `axi_first_200ns_cycles.csv` | 检查器导出的前 200 ns 有效周期视图，用于定位初始时序 |
| `wave_audit/handshakes_from_vcd.csv` | 独立波形审计重新恢复的握手记录 |
| `wave_audit/first_48ns_edges.csv` | 前 48 ns 采样沿，用于复位、训练后首请求定位 |
| `wave_audit/summary.json` | VCD/CSV 一致性、VALID 与负载保持、AW/W→B、AR→R、LAST 和排空检查 |

`axi_events.csv` 中的 data 和 strb 是**十进制总线整数**，不是按地址排列的字节串；
`aou_events.csv` 的 `data_hex` 则是从最高 lane 到最低 lane 输出的总线数值。
例如，输入 `00010203...1f` 在总线十六进制视图中显示为 `1f1e...03020100`，两者含义相同。

外部监视器记录的 W 行没有可用的 ID/地址来源，相关列为 0；必须根据 AW 顺序恢复其所属 burst。
R 行用 RID 关联 AR 获取地址。`aou_events.csv` 的 W 行会填入恢复后的地址，不能机械地逐列
比较这两个 CSV。`cycle` 是监视器的上升沿计数，包含复位期间边沿；时间关联应优先使用 tick。

### 3.2 UCIe 与消息关联

| 文件 | 内容与用途 |
|---|---|
| `ucie_flits.csv` | 记录两个方向、两端观测到的实际 Flit，包括时间、端点、方向、事件、序号、尝试次数、重放、状态、长度和原始字节 |
| `ucie_soc.csv`、`ucie_mem.csv` | 上述日志按 SOC/MEM 端点拆分 |
| `aou_summary.json` | 目标读写次数、读写拍数、内存完成数、Flit 数以及重放和错误统计 |
| `aou_check_summary.json` | AXI/桥接/波形/传输计数与数据的一致性检查 |
| `aou_messages.csv` | 从原始 Flit 解码出的 ReadReq、WriteReq、WriteData、ReadData、WriteResp、Credit 等消息 |
| `flit_pairs.csv` | 按方向和序号关联发送与接收记录，包含传输延迟、尝试次数和最终状态 |
| `axi_flit_path.csv` | 每个 AXI 握手关联的消息、资源平面、Flit 序号区间、发送和接收时间 |
| `link_check_summary.json` | 独立解码检查结果、观测数量、已交付和退出时仍在链路中的 Flit 数 |

FWD 是 SOC→MEM，REV 是 MEM→SOC。`TX_FDI/RX_FDI` 是适配器边界事件，
`TX_FRAME/RX_FRAME` 是链路帧事件；相同请求会有多条日志记录，不能将行数当作请求数。
当前 FDI 记录 250 字节、物理帧记录 256 字节，由现有链路编码决定。

退出时，链路中允许保留**仅携带信用流控消息或内容为空**的在途 Flit。如果仍有业务消息尚未交付，检查就会失败。
本次 SMOKE 的 `fdi_in_flight_at_exit=1` 属于这种情况，不表示 AXI 读写事务尚未完成。
Flit 总数还包括传输信用消息的 Flit，因此不能直接将它与 AW/W/B/AR/R 的次数等同起来。

### 3.3 在线内存、DRAM 和 DFI

| 文件 | 内容与用途 |
|---|---|
| `memsim_config.json` | 实际采用的内存标准、通道、step 周期、原生事务粒度、队列、窗口和 PHY 类型 |
| `memsim_bridge.csv` | 记录 `accept/submit/submit_stall/complete/return` 事件，包括 burst 序号、AXI ID、地址、字节数、偏移、原生子请求 ID、时间、数据和掩码 |
| `memsim_bridge_summary.json` | AXI burst 数、原生子请求数、错误响应数、提交与响应停顿次数 |
| `memsim_core.json` | 原生提交和返回数、周期数、命令与 DFI 事件数，以及命令与 DFI 错误数 |
| `memsim_commands.csv` | ACT、RD、WR、PRE、REF 等实际调度命令，包含 request_id、周期和地址映射 |
| `memsim_dfi.csv` | DFI 命令和数据事件及其来源、拍数、地址和初始化状态 |
| `memsim_dfi_signals.csv` | 行为级 DFI 信号、写数据、写掩码、读数据及使能和有效信息 |
| `memsim_image.csv` | 最终内存内容、初始化标记、地址映射等元数据 |
| `memsim_stats.txt` | 原生模型的附加运行统计 |
| `memsim_check.json` | 将 AXI/Flit、内存子请求、DRAM/DFI 和最终镜像逐项关联后的检查结果 |
| `memsim_journeys.json` | 每个 burst 的完整访存轨迹，包括原生子请求、完成情况和实际 DRAM 命令 |

桥接日志中的地址是 AXI **绝对地址**，原生命令和镜像中的 address 是**窗口内偏移**：
`native_address = axi_address - base`。默认 AXI 地址 `0x9000001c` 对应镜像地址 `0x1c`。
默认窗口较大，镜像按已访问的原生粒度稀疏导出；本次 SMOKE 只导出了两个 32 字节行，
并非缺少 768 MiB 数据。未写入位置的模型初值为零。

AXI burst 可以拆分为多个原生子请求。默认 HBM4 的原生粒度为 32 字节，
因此本次 64 字节 burst 拆为 2 个子请求，4 字节窄拍对应 1 个子请求。
`mem_id`/`request_id` 是原生子请求编号，与 AXI ID 含义不同。

桥接 `tick` 的单位是 fs；原生 `cycle/issued_cycle/completion_cycle` 需乘以
`memsim_config.json.period_fs` 才能换算为仿真时间。默认内存 step 为 250000 fs，即 0.25 ns，
不同于 AXI 的 2 ns 周期；配置还会记录 tCK 等参数，这些周期不能混用。
桥接写掩码字符串中，字符 1 表示写入；DFI 的 `dfi_wrdata_mask` 按字节记录，00 表示允许写入，ff 表示屏蔽写入。

### 3.4 如何追踪某一笔请求

1. 在 `responses.json` 中查找地址、ID、开始和完成时间，并确认响应及读回数据。
2. 在外部 `axi_events.csv` 中查找 AW/AR 及对应的 B/R；必要时打开 VCD 查看 READY/VALID。
3. 根据 `axi_flit_path.csv` 中的 `channel + axi_id + axi_tick_fs` 查找传输消息和往返序号，
   再查看 `aou_messages.csv` 和 `flit_pairs.csv` 中的原始链路解码记录。
4. 根据 `memsim_journeys.json` 中的 burst、AXI ID、地址和时刻，在 `memsim_bridge.csv` 中定位
   accept→submit→complete→return 过程；再通过 mem_id 关联 DRAM 命令和 DFI 数据。
5. 查看 `memsim_image.csv` 中对应的窗口内偏移，核对最终字节。最终镜像只反映最终状态。中间读值应以逐笔响应为准。

ID 可以在前一笔事务完成后复用，因此不能只按 ID 关联整份日志。命令时序也可能受刷新和队列影响，
不能仅凭某个配置名推断整段运行的延迟必然单调变化。

## 4. SMOKE 的通过条件与实际执行结果

统一运行命令为 `./run.sh smoke`。本次实际执行日期为 2026-09-25：

```bash
./run.sh build
./run.sh smoke --output results/smoke-20260925-docs
./run.sh test --output results/acceptance-20260925-smoke
```

上述目录已保存本次运行的证据。重跑时应省略 `--output`，或指定另一个新目录。
完整原始波形和日志位于本机 `results/smoke-20260925-docs/`。
便于随源码审阅的关键数值和判据已汇总在本文，历史结果目录已移出项目树。

SMOKE 通过必须同时满足：

- 进程正常退出，`summary.json.passed`、`summary.json.smoke_passed` 和
  `smoke_summary.json.passed` 均为 true。
- 6 笔操作的身份、响应和完成顺序正确，所有响应均为 OKAY；四次读均满足显式 expected 和独立字节模型。
- AW=2、W=3、B=2、AR=4、R=7；VCD 与 CSV 记录一致，VALID 和负载保持正确，LAST 正确，且没有未完成的 AXI 请求。
- 实际观测到 B/R 反压；窄拍 WDATA 位于 lane 28～31，WSTRB 为 `0x50000000`，最终窄拍回读值为 `aa1dcc1f`。
- 原始 Flit 解码结果与 AXI 数据一致，六笔 burst 均经过在线内存；10 个原生子请求全部返回。
- DRAM 中有 7 个 RD、3 个 WR。DFI 数据、掩码和最终镜像均正确，命令与 DFI 错误数均为零。

本次实际结果：

| 检查 | 实测值 |
|---|---|
| SMOKE | PASS，6 笔事务、18 次五通道握手 |
| B/R 反压采样沿 | B=8、R=28；另观测到 W=4 |
| 在线内存 | 6 个 burst、10 个子请求，提交=返回=10 |
| DRAM 数据命令 | RD=7、WR=3；另有 ACT=2、PREpb=1、REFpb=20，命令总数为 33 条 |
| DFI 数据事件 | 18；包括命令等事件在内，DFI 事件总数为 51，错误数为 0 |
| 最终镜像 | 64 字节；仅将模式数据偏移 28、30 处的值改为 aa、cc |
| 末笔响应完成时间 | 676000000 fs = 676 ns |
| 完整回归 | 原生测试 19/19、在线 C ABI、场景 8/8 均通过；拒绝了 6 类非法输入及损坏的读返回 |

各笔时间从当次实际 responses.json 提取并保存在下表：

| ID | 操作 | 开始 ns | 完成 ns | 往返 ns |
|---:|---|---:|---:|---:|
| 1 | 初始 64 字节读 | 24 | 122 | 98 |
| 2 | 64 字节写 | 124 | 416 | 292 |
| 3 | 完整回读 | 418 | 486 | 68 |
| 4 | 4 字节掩码写 | 488 | 548 | 60 |
| 5 | 掩码写后读取 64 字节 | 550 | 618 | 68 |
| 6 | 掩码写后读取 4 字节 | 620 | 676 | 56 |

这些是当前固定配置下的记录值。SMOKE 不会将这些精确时间设为跨版本通过条件。
完整回归的延迟反馈用例另外检查同一笔首写的往返时间，从 scale=1 的 84 ns 增至 scale=4 的 144 ns。

同日的公共实现拆分记录显示，测试通过了 7 个原有场景、19 项原生测试和在线 C ABI；
加入固定 SMOKE 后，发布复验和 Vortex 目录适配记录均显示 8 个场景通过。
SMOKE 教程还验证了通用运行、Python 检查入口和完整链路路径。错误掩码和错误期望值均被拒绝。
上述历史目录中的关键结果已汇总于本文；新的原始输入、响应和检查输出仍写入 results。

## 5. 失败如何判定，覆盖边界在哪里

| 现象 | 判定与排查 |
|---|---|
| 没有 `build/axi_storage` 或动态库无法加载 | 构建或加载失败；先执行 `./run.sh build`，此时不能判定运行通过 |
| 提示结果目录已存在 | 更换为新目录；旧结果会保留 |
| 禁用 Python 断言 | SMOKE 拒绝运行；清除 `PYTHONOPTIMIZE` 并使用正常模式的 Python |
| JSON 非法、地址未对齐或跨越 4 KiB 边界 | 输入被拒绝，不会生成虚假的成功响应 |
| 链路训练或 AXI watchdog 超时 | 仿真失败；查看 run.log，不能凭部分日志判定通过 |
| 仿真退出码为 0，但字节、握手或 Flit 不一致 | 验收失败，总摘要为 false；退出码为 0 只表示仿真程序本身未抛出错误 |
| 通用运行检查通过，但 SMOKE 覆盖计数或窄拍断言失败 | SMOKE 专项检查失败，两个摘要均为 false |
| 命令或 DFI 出错，或原生请求未返回 | 在线内存验收失败；沿 memsim_journeys 追踪 |

本次还执行了以下失败路径验证，结论从当次 negative_checks.json 整理：

1. 再次运行并使用已存在的 SMOKE 结果目录时，命令被拒绝；逐文件比较后确认原结果全部未变。
2. 设置 `PYTHONOPTIMIZE=1` 后运行，命令被拒绝且不创建结果目录。
3. 验证脚本在内存中复制输入，将部分写 strobe 从 5 改为 15，并将后续期望数据改为完整写入后的值。
   真实仿真和通用审计均通过，但 SMOKE 的 WSTRB 覆盖检查失败，两个摘要均为 false。
   固定的 `examples/smoke.json` 未被修改。这份预期失败的原始证据保存在
   `results/smoke-20260925-negative-coverage/`，不计入成功的 SMOKE 场景。

这个短用例用于验证固定 HBM4 配置下的基本链路、数据正确性、多拍传输、掩码和响应反压。
它不覆盖并发压力、ID 复用、所有 AxSIZE、256 拍上限、所有内存标准、错误注入重放、窗口外错误、
运行中复位或处理器计算。更广泛的覆盖可通过 `./run.sh test` 和 [examples/edge_cases.json](../../axi_StorageStacked/examples/edge_cases.json) 获得。
PHY/DFI 使用行为模型；HBM4 当前配置记录了 23 个临时时序项。SMOKE 不用于物理接口或工艺签核。

## 6. SMOKE 对项目做了哪些更改

### 6.1 源码与入口改动

| 文件 | 新增／修改内容 | 作用 |
|---|---|---|
| `docs/INPUTS.md` | 新增配套输入文档 | 说明信号、JSON、配置、字节通道、启动顺序和固定 SMOKE 输入 |
| `docs/OUTPUTS.md` | 新增输出文档 | 说明返回值、结果文件、实测数据、失败判定和本次改动清单 |
| `examples/smoke.json` | 新增六笔固定事务及四组明确的读期望值 | 覆盖初始值、完整写入后回读、掩码写和窄拍读 |
| `scripts/smoke.py` | 新增 `run_smoke()` 和命令行入口 | 调用现有 `run_case()`，增加固定覆盖、lane、WSTRB、原生 RD/WR 计数检查，并生成 SMOKE 报告 |
| `run.sh` | 增加 `smoke` 分支和帮助信息 | 提供可复制的统一入口 `./run.sh smoke [--output 新目录]` |
| `scripts/test.py` | 在原有七个场景之外调用 `run_smoke(output/'smoke')` | 完整验收扩展为八个场景；摘要包含 smoke；保留原生 19 项测试和 C ABI 检查 |
| `README.md` | 增加两篇文档和 SMOKE 命令链接 | 可从项目首页直接访问输入、输出和快速验收说明 |
| `ACCEPTANCE.md` | 追加本次执行命令和结果 | 保留旧验收记录，并补充新 SMOKE 和八场景回归的证据 |
| `docs/OUTPUTS.md` | 集中记录固定 SMOKE 的关键数值、验收判据和失败路径结论 | 历史结果目录已移出项目树；新的原始证据由 results 保存 |

通用 `scripts/run.py`、C++ 文件主设备、AXI 端口定义、存储桥接、UCIe、mem_sim 和 CMake 配置，
以及项目版本均保持原样。本次没有添加测试 RAM、预写内存捷径、功能旁路或处理器依赖。
新增 SMOKE 通过固定输入和断言配合使用现有真实链路。

`run_smoke()` 按以下顺序执行：检查断言模式和新目录 → 读取固定 JSON → 调用通用仿真并完成全部链路审计
→ 检查 SMOKE 覆盖 → 写专属报告并在总摘要标记 smoke_passed。
覆盖检查失败也会改写总摘要为 false，避免底层 run 已通过而顶层 SMOKE 误报成功。

### 6.2 运行一次 SMOKE 会修改什么

运行时会新建结果目录，并将本次运行的配置、响应、日志、波形、内存镜像和审计报告写入该目录。
运行会复用预先构建的 `build/axi_storage`，不会在运行期间修改源码或示例输入。
`./run.sh build` 是单独的准备步骤，会更新 build 目录中的编译文件；完整 test 还会为原生测试和
其他场景生成结果文件。

在本次仿真的 mem_sim 中，SMOKE 先读取零值，再向地址
`[0x90000000, 0x90000040)` 写入 64 字节，最后将 `0x9000001c` 处的值改为 aa，将 `0x9000001e` 处的值改为 cc。
其余字节保持模式值。末次窄拍读的结果因此是 `aa1dcc1f`。
进程退出后会保存导出的内存镜像；下次独立运行时会创建新的内存状态，不会自动导入上次的镜像。
它不会改变两个处理器驱动进程的内存，也不会访问主机物理地址 `0x90000000`。

源码变更和仿真写入是两回事：前者是新增文档、向量和验收入口，后者是为了验证本项目
真实读写能力，在模型地址空间中执行的两笔 AXI 写事务。

## 7. 第一次读结果时，只追一笔请求

先在 `responses.json` 中找到目标读操作，记下 ID、地址以及开始和结束时刻。
例如，读取一个 4 字节数时，若返回 `"29000000"`，表示这四个字节是 `29 00 00 00`。
按小端格式将其解释为整数，结果为 41；VCD 中整条 256 位信号按比特位显示，因此外观看起来可能不同。

然后在 `axi_events.csv` 中对照该次 AR 和 R，检查实际握手、ID 和响应码。
文件驱动会按顺序执行操作，因此可以复用已完成操作的 ID；关联请求时，要同时查看顺序、地址和时间，
不要把所有 ID 相同的行都拼成一笔访问。

| 问题 | 正确读法 |
|---|---|
| 为什么 CSV 有很多行？ | AW、W、B、AR、R 分别有记录；多拍传输也会增加数据行 |
| 为什么写响应没有读数据？ | B 表示写入的完成状态，读数据由 R 返回 |
| 某个检查文件 passed=true 就结束了吗？ | 还要查看最终 summary；SMOKE 还需通过专属检查 |
| 看到时间 2000000 是多久？ | 如果单位是 fs，则为 2 ns |
| 可视化网页空白怎么办？ | 保留配套 JS 和数据目录，先查看原始 JSON、CSV 和日志 |

第 4～6 节记录了 2026-09-25 增加 SMOKE 时的运行情况和改动，
其中的历史时间和计数不能作为本轮文档更新的实测结果。
新输入、版本或参数是否通过，应查看新结果目录，不要修改历史结果来适配当前说明。
