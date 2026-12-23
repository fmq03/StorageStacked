# cfg指南

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/mem_sim/`](../../../../axi_StorageStacked/mem_sim/)。

本篇介绍配置字段的含义、单位、可修改范围及参数之间的联动关系。构建和运行方法见[项目指南](项目指南.md)，结果和指标见[输出指南](输出指南.md)，来源及验证范围见[审计说明](审计.md)。
命令默认在 `axi_StorageStacked/mem_sim/` 执行。配置表使用完整键名；`mats_per_subarray_x/y` 表示 `_x`、`_y` 两个字段，斜杠或通配符不属于实际键名。解析器会归一字段名大小写，建议沿用模板写法。

<a id="usage"></a>

## 1. 配置使用流程

日常从 `configs/hbm.cfg` 或 `configs/lpddr.cfg` 复制一份自包含配置，再修改副本。
HBM 家族可选 hbm3 或 hbm4，LPDDR 家族可选 lpddr5 或 lpddr6，无需另外加载开发者配置。
`configs/validation/` 用于在统一命令行下进行验证，不能当作完整的器件组织配置；
`examples/configs/` 是自包含演示，`experiments/local/` 是研究用例。

```bash
mkdir -p experiments/local outputs/cfg_example
cp configs/hbm.cfg experiments/local/my_model.cfg
# 编辑副本，选择 [model] base_standard 和下面需要的输入项
./build-clang-debug/hbm_sim --config experiments/local/my_model.cfg \
  --check-config --dump-resolved-config outputs/cfg_example/resolved.cfg
./build-clang-debug/hbm_sim --config experiments/local/my_model.cfg \
  --requests 128 --stats-json outputs/cfg_example/result.json \
  --dump-timing-table outputs/cfg_example/timing.csv
```

只有确实需要新建副本时才执行 cp，避免覆盖已有实验。LPDDR 配置同理，只需替换复制源。
`--check-config` 检查当前选中的参数组合，但不会运行请求；检查通过后仍需进行小规模数据和时序回归。
最终默认值由“内置标准 profile + 当前配置 + 所选 section”共同决定，不要把模板中省略的字段视为零。
`resolved.cfg` 是可重新加载的生效配置快照，不适合作为只需修改少数主参数的简洁模板：
其中已展开派生值；修改几何或速率时，也要省略相应派生字段。只有 2.2 节列出的字段支持 auto，
普通 Timing 字段不支持 auto。

### 1.1 分节、选择和优先级

```text
内置标准基准 < 公共 section < family < standard < preset < override < CLI
```

只有所选 standard/preset 对应的段会生效。CLI 优先级不受其位于 `--config` 前后影响；
多份配置也按全局 layer 合并，不是后一份配置中的所有字段都无条件覆盖前面的值。
`[override]` 表示一个覆盖段名，并不意味着其后的所有文本都会一直作为覆盖项：读到下一个 section 后，作用范围就会改变。

| 推荐 section | 职责及简写 |
|---|---|
| `[meta]` | schema_version；extends 相对当前配置文件解析，不相对运行目录 |
| `[model]` | name、base_standard、preset |
| `[memory_system]` | stack_count、入口、QoS、响应容量 |
| `[frontend]` | pattern、requests、trace、seed、注入和地址范围 |
| `[controller]` | 读写队列、水位 |
| `[controller.scheduler]` | type → scheduler |
| `[controller.row_policy]` | type → row_policy；cap → row_policy_cap |
| `[controller.addr_mapper]` | address_mapping、channel_mapper |
| `[controller.refresh]` | 刷新、RFM、控制器低功耗 |
| `[phy]` | mode → mem_phy_mode；command_fifo_depth 等省略 phy_ 前缀 |
| `[storage]` | backend → memory_backend；capacity_bytes → memory_capacity_bytes；chunk_size/chunk_cache_entries |
| `[power]`、`[thermal]` | enabled/source/scale、enabled/ambient_c 等组件简写 |
| `[reliability]`、`[reliability.payload]`、`[fault_injection]` | 接口保护开销、payload ECC、注错 |
| `[standard.hbm3.organization]` 等 | 仅该标准的逻辑组织与主参数 |
| `[dram.timing]`、`[timing.<名称>]` | Timing 及本段 source/reference；名称不是自动获得可信度 |
| `[audit]`、`[validation]` | 来源标识、可信度模式与严格门槛 |
| `[outputs]` | summary/diagnostic、结果和各类轨迹路径 |
| `[override]` | 本次研究的差异，使用完整 canonical key |

section、别名和重复键规则由 [document.cpp](../../../../axi_StorageStacked/mem_sim/src/config/document.cpp) 定义。
不能假定每个配置字段都能通过同名 `--xxx` 参数传入；可用 CLI 参数以 `--help` 为准。

<a id="coupling"></a>

## 2. 可修改项与联动

### 2.1 三类输入

| 类别 | 例子 | 修改方式 |
|---|---|---|
| 主参数/独立策略 | 行列数、BG、banks、data_rate、请求数、调度器、后端 | 修改需要研究的变量，并固定其他条件 |
| 可推导字段 | speed_bin、density、tCK、默认 data_bus_bits | 通常省略；支持 auto 的项可写 auto；显式值会参加一致性检查 |
| 审计标签 | model name、timing_profile、vendor_profile、mode_profile、parameter_reference | 记录身份和依据；仅更改名称不会生成器件或算法 |

算法只能从已有实现中选择：scheduler 可选 fcfs/frfcfs；row policy 可选 open_page/closed_page/closed_cap；
backend 可选 sparse/mmap_sparse/chunk_file；PHY 可选 direct/behavioral。输入未识别的值会报错，不会自动回退。
时序 source 不是装饰性标签，会影响来源检查；不能随意把研究值标为 vendor 来绕过校准。

### 2.1.1 如何看每项的“修改建议”

第 3 节的每张参数表都增加了“修改建议 / 联动项”列，同一行合并显示的字段适用该行建议；
字段别名和分节简写仍按第 1.1 节的规则解析。修改前先查看这一列，再核对字段含义和实现边界。

| 建议用语 | 操作含义 | 典型字段 |
|---|---|---|
| 一般固定 / 保持基准 | 常规用例沿用所选协议的实现约定；专项研究可以修改，但需重新验证受影响的行为 | schema_version、tick_multiplier、HBM ranks |
| 可单独改动 / 可选策略 | 可将该项作为实验变量，通常无需同时重填其他输入；仍须满足取值范围和启用条件 | requests、seed、scheduler |
| 一般省略 / 自动派生 | 优先修改主输入，由解析器计算本项；仅在明确支持时使用 auto 或约定的 0 | density_gb、tCK_ps、memory_capacity_bytes |
| 联动修改 / 核对 | 检查列出的相关项是否仍然一致；不要求每次都修改所有相关数值，也不表示代码会自动同步这些数值 | line_size、write_high_watermark、lpddr_dvfs_mode |
| 审计标签 / 校验项 | 标签用于记录依据，校验项用于决定接受条件；来源标签和校验模式可能影响是否报错 | vendor_profile、timing_override_source、validation_mode |
| 条件项 / 一般校准 | 仅在相关后端、协议或功能启用时才有意义；绝对数值应来自目标工作点或实验校准 | memory_chunk_size、PHY pipeline、IDD、热系数 |

“一般固定”是日常使用建议，不是新增的配置限制。“可单独改动”也不代表该项不会影响性能、
温度或容量。例如，只改 requests 就能改变运行时长，但无需同时修改 Timing。

自动推导分三种情况。density 等字段可以省略，也可以填 auto。后端容量和部分 DFI 字段
用数值 0 表示按默认规则推导。普通 Timing 参数沿用基准值，或根据明确的依赖关系计算，不能一律填 auto。
显式输入会固定该项或触发校验，具体条件见 2.2 节和 3.6.12 节。

例如，调小 rows/columns 后，可以先让模型自动推导 density，再核对请求的地址范围。调整 scheduler
时只需在 fcfs/frfcfs 中选择一种策略。调整写队列水位时，还要检查 low/high 的大小关系。做对照实验时，应记录最终的
resolved 配置及其来源。研究参数通过合法性检查，并不代表配置符合某款实际器件的规格。

### 2.2 明确的推导关系

设 C 为每个 Stack/器件实例的几何容量（Byte），T 为单事务 payload（Byte）：

```text
C = channels × pseudo_channels × sids × ranks
    × bank_groups × banks_per_group × rows × columns × T
系统容量 = C × stack_count
HBM density_gb = C × 8 / 2^30 / stack_height
LPDDR density_gb = C × 8 / 2^30 / (channels × pseudo_channels × ranks)
speed_bin_mbps = data_rate_mbps
HBM tCK_ps = 4,000,000 / data_rate_mbps
LPDDR tCK_ps = 2,000,000 × WCK:CK / data_rate_mbps
tick_duration_ps = tCK_ps / tick_multiplier
默认 data_bus_bits = channels × pseudo_channels × 基准每 PC/SC 的 DQ 位宽
```

这里按 2^30 bit 核对以 Gb 表示的密度，GiB 则按 2^30 Byte 计算；columns 表示事务列数，
其容量已经乘以 T，因此不要再乘 prefetch 或 burst。HBM 容量乘积中的 SID 是逻辑寻址维度，
不等于“一个 SID 就是一颗 die”；stack_height 用于物理映射和密度分摊，不应在 C 的乘积之外再次计入。
HBM 的 ranks=1 是中性软件维度，不表示标准定义了可自由堆叠的 Rank 层。
bank_groups/banks_per_group 的计数范围是逻辑 PC/SID/rank，不代表整颗 die 的 bank 总数。

所有配置中的 `columns` 都表示事务槽，单位不因验证用途而改变。HBM4 BL8 的 32 个槽
恰好对应 JESD270-4A Table 4 中的 CA[4:0]，不能笼统地说它“不是原始列地址数”。
HBM4 8Hi 每 SID 有 2 BG，2 个 SID 合计每 PC 4 BG，与 Table 5 的 PC 口径一致。
4/8/12/16Hi 对应 1/2/3/4 SID，是 HBM4 标准规定的组织关系；12Hi 没有 Ramulator 预设，
不代表没有 JEDEC 依据。本次对 HBM3/LPDDR5 的核对来自外部源码，未取得相应 JEDEC 原文。

| 修改项 | 自动变化 | 仍需自己确认 |
|---|---|---|
| rows、columns、BG、bank、PC、SID、rank、channel | 几何容量和折算 density；channel/PC 可能影响默认总位宽 | 地址映射、热位置和刷新分支；不会自动补全为厂商组织 |
| stack_count | 实例和控制器数量、总容量、理论总带宽 | 每实例文件、工作集分布、注入压力 |
| stack_height | HBM 在 SID 为 auto 或未指定时先推导 SID，再计算容量、density 和物理 layer | 显式整数 SID 保持不变；不支持的层数需显式指定研究组织 |
| data_rate_mbps | speed_bin、tCK、profile 中时间项展开 | 用户显式 nCK 不会自动保持原 ns；RL/WL 需目标模式表 |
| LPDDR5 lpddr_wck_ratio | CK 换算；仅允许 2 或 4 | 速率和模式有效性 |
| LPDDR6 lpddr_wck_ratio | 当前仅实现 2:1 | 其他比例会拒绝，不能视为自由连续参数 |
| LPDDR6 低速运行点（项目枚举 low） | 选择低速流程分支；data_rate 必须与 lpddr_low_data_rate_mbps 一致。这不等同于 JEDEC 对 DVFSL 档位的定义；只有速率 <=3200 Mb/s 时才使用 JEDEC DVFSL timing/nACU 列，4267 等研究运行点则回退到 non-DVFSL 列 | 模式恢复/训练约束 |
| nRAS 或 nRP | 未显式覆盖 nRC 时，推导 nRC=nRAS+nRP | 显式 nRC 必须通过校验，且不能小于两者之和 |
| nRFC/nRFCpb | 对非 LPDDR6 配置，若未显式覆盖，nRFMab/nRFMpb 会跟随其值 | LPDDR6 的 RFM 时长独立，不能套用相同规则 |
| memory_capacity_bytes | 设置后端地址上限；设为 0 时使用几何容量 | 不改变 DRAM 几何；输入范围必须同时满足几何容量和后端容量限制 |
| thermal 网格、chunk 缓存 | 热离散精度或宿主缓存开销 | 不改变 DRAM 逻辑容量 |

只有 speed_bin_mbps、data_rate_mbps、density_gb、tck_ps、data_bus_bits、sids 支持此处所述的 auto
输入方式。不要给任意 timing 字段或算法填写 auto。`dram_transaction_bytes=0`、
以及 DFI 中约定的 0，都是各自的默认推导约定，不等同于通用 auto。

显式指定的 density/speed/tCK 与推导值冲突时会报错；tCK 允许整数 ps 表存在有限舍入误差。
显式设置的 data_bus_bits 可作为独立研究位宽，不必等于默认位宽公式的结果，但仍须通过合法性校验。
HBM 的 SID 自动推导规则仅适用于本模型支持的 4/8/12/16Hi 组织。对于其他层数，必须用正整数显式指定
SID，不能靠取整推算出“标准组织”。显式设置的 SID 不随层数变化，也不代表该组织已获厂商认证。
例如，将 HBM4 主模板从 8Hi 改为 16Hi，同时保持 `sids=auto` 和其他几何参数不变，SID 会从 2 增至 4，
每 Stack 容量会从 32 增至 64 GiB，折算后的每 die 密度仍为 32 Gibit；若同时显式设置 `sids=2`，
则容量仍为 32 GiB，密度变为 16 Gibit。刷新参数按现有 Timing 规则使用最终密度和层数。
新建模型时，如果省略 SID，系统会按指定层数推导。对于已有模型，如果只覆盖无关字段，库会保留原有的 SID。
如需按当前层数重新推导，请显式传入 `sids=auto`。配置快照会导出具体的整数值，确保重放时采用相同的存储组织。
参数间的联动并不意味着所有看似相关的参数都会自动改变：实际逻辑见
[resolve_coupled_inputs / apply_coupled_model](../../../../axi_StorageStacked/mem_sim/src/config/model.cpp)。

### 2.3 小容量自定义例子

在复制的 HBM 配置末尾已有的 `[override]` 段中写入（不要再创建同名段）：

```ini
rows = 1024
columns = 16
density_gb = auto
```

选择 HBM3 后，这会缩小逻辑容量并重新计算 density，不会继续显示原来的标称密度。
保持 data_rate、事务宽度和调度策略不变，先按第 1 节执行 check-config，再进行小规模读写。
若副本或快照中显式设置过 density/tCK/speed，应删除对应的冗余输入，或改为允许的 auto；
有意固定不一致的值不会被静默接受。

<a id="reference"></a>

## 3. 详细参数字典

默认数值以当前主配置叠加内置 profile 后的解析结果为准；以下说明字段单位、作用范围和修改条件，
不再复制四套易漂移的默认数字表。参数标签的证据要求集中见[审计](审计.md)。

<a id="appendix-a-1"></a>

### 3.1 实验和输入

| 配置键/CLI | 含义 | 可否自定义/注意事项 | 修改建议 / 联动项 |
|---|---|---|---|
| `standard` / `--standard` | hbm3/hbm4/lpddr5/lpddr6 | 可；会改变默认 traits/profile | 联动修改：选择已有协议基准；同时核对 PHY 协议、组织、模式和显式 Timing |
| `pattern` | stream/random | 可；存在 trace 时由 trace 驱动 | 可单独改动：负载规模、实验条件或显示选项；按本行取值限制设置 |
| `trace` / `trace_path` | trace 文件 | 可；相对路径以运行目录解析 | 联动修改：配套 trace 格式、requests、line_size 和地址容量；启用后不再按合成模式理解流量 |
| `requests` | host 请求上限；trace 中为 0 时表示全部请求 | 可 | 可单独改动：负载规模、实验条件或显示选项；按本行取值限制设置 |
| `read_ratio` | 合成读比例，百分数 | 可，0–100 | 可单独改动：负载规模、实验条件或显示选项；按本行取值限制设置 |
| `seed` | 随机种子 | 可；可复现必须保存 | 可单独改动：负载规模、实验条件或显示选项；按本行取值限制设置 |
| `random_address_space_bytes` | random 模式的聚合地址空间上限；0 表示 stack_count × 单实例几何容量 | 可；须按 line_size 对齐，且至少容纳一个 HostRequest；小型文件后端建议显式设置 | 可单独调整工作集；设为 0 时取 stack_count × 单实例几何容量；显式范围须同时满足请求对齐要求和每实例后端容量限制 |
| `addr_stride` | 合成地址步长，单位为 byte | 可；建议与 transaction/line 对齐 | 联动核对：line_size、dram_transaction_bytes、请求数和地址上限；越界步长不会自动修正 |
| `inject_interval` | 前端注入间隔，单位为 controller tick | 可；是性能曲线的主要自变量；`0` 表示所有合成请求从 cycle 0 开始尽快注入 | 可单独调整负载压力；`1` 表示每个 tick 注入一个请求，`0` 表示不按时间节流、以饱和方式注入；比较实验时需明确记录 |
| `init_sequence` | none/auto/hbm/hbm3/hbm4/lpddr/lpddr5/lpddr6/lpddr6_full | 可；必须与标准族匹配；`lpddr6_full` 还会覆盖低功耗往返序列 | 可选择已有序列；需与 standard 及低功耗/WCK 能力一起核对 |
| `init_sequence_interval` | 控制序列的命令间隔 | 可 | 可单独调整序列间隔；需结合 init_sequence 和 Timing 验证，不能绕过命令合法性检查 |
| `max_cycles` | 系统周期上限 | 可；达到上限不代表正常完成 | 可单独改动：负载规模、实验条件或显示选项；按本行取值限制设置 |
| `progress_interval` | 每经过 N 个 system cycle，向 stderr 输出一次进度 | 设为 0 时关闭；不改变仿真结果 | 可单独改动：负载规模、实验条件或显示选项；按本行取值限制设置 |
| `stats_view` | summary / diagnostic | summary 用于日常简要报告；diagnostic 用于按需查看内部字段 | 可单独改动：负载规模、实验条件或显示选项；按本行取值限制设置 |

<a id="appendix-a-2"></a>

### 3.2 Profile、组织与时钟

| 配置键 | 含义 | 替换规则 | 修改建议 / 联动项 |
|---|---|---|---|
| `timing_profile` | Timing 来源身份标签 | 自定义名称不会生成时序；基准由协议与参数展开 | 审计标签：可按实际依据修改；仅更改名称不会生成参数、算法或合规能力 |
| `vendor_profile` | 厂家/器件身份标签 | 名称不代表参数已校准；必须有真实参数和来源证据 | 审计标签：可按实际依据修改；仅更改名称不会生成参数、算法或合规能力 |
| `mode_profile` | 模式审计名称 | 不会根据名称中的子串切换功能；保护、效率、DVFS 等字段需显式设置 | 审计标签：可按实际依据修改；仅更改名称不会生成参数、算法或合规能力 |
| `timing_override_source` | vendor/jedec/external_reference/research_default/derived | 按所在段绑定；同段内的顺序不影响来源，默认值为 research_default | 审计/校验项：按真实来源填写；需与 parameter_reference、validation_mode、strict_timing_table 一起核对 |
| `speed_bin_mbps` | Timing 速率选择，单位为 Mb/s/pin | schema 3 通常省略，随 data_rate_mbps 推导；冲突时会报错 | 一般不手动填写，省略或设为 auto 可随 data_rate_mbps 推导；显式值必须一致 |
| `density_gb` | 单位为 Gibit；HBM 按平均每 die 计算，LPDDR 按每子通道/rank 计算 | 所有版本均根据几何推导，可为小数；显式值必须与推导值一致 | 一般不手动填写，省略或设为 auto 可根据几何推导；HBM 还会按 stack_height 分摊，不能单独指定不一致的密度 |
| `stack_height` | 物理 die 层数 | HBM 自动推导 SID 时的主输入；影响物理映射和密度分摊，但不会在逻辑容量乘积之外再次计入 | 联动修改：影响 HBM 的自动 sids、density 和物理层映射；显式设置的 sids 不会随之改变 |
| `strict_timing_table` | 禁止使用未经校准的必要默认值 | 目标器件参数齐全后应设为 true | 校验开关：根据依据是否齐全决定；需与 Timing 来源及 validation_mode 配套，设为 true 不代表通过标准认证 |
| `data_rate_mbps` | 单位为 Mb/s/pin，表示外部每 pin 的数据率 | 主输入；会联动时钟和速度档，见第 2 节 | 可修改的主输入；会联动 speed_bin_mbps、tCK、LPDDR WCK/DVFS；还需核对显式 Timing、RL/WL |
| `data_bus_bits` | 每实例接口总位宽，单位为 bit | 省略时自动推导；显式研究位宽须符合模型合法性要求 | 一般省略或设为 auto，根据 channels、pseudo_channels 和基准 DQ 宽度推导；显式研究位宽需配套核对事务/DFI |
| `prefetch_size` | 保留的内部预取/BL 相关身份字段 | 当前不会自动推导 transaction、columns 或 nBL；修改此项不会切换突发模式 | 一般沿用基准值：当前仅作身份字段，不会自动改变 nBL、columns 或事务字节数 |
| `line_size` | host line，单位为 byte | 可修改；可拆分为多个 transaction | 联动修改：需核对事务拆分、trace payload、stack_interleave_bytes、random 地址对齐和步长 |
| `dram_transaction_bytes` | 单次 RD/WR 的 payload，单位为 byte | 可修改；必须满足 burst/总线组织要求 | 一般沿用协议基准；修改时核对 nBL、DQ/DFI、line_size、columns 和容量；设为 0 时的回退机制不等于协议自动选型 |
| `tck_ps` | 时钟周期，单位为 ps | 谨慎修改；应由速度档推导 | 一般不手动填写，省略或设为 auto 后根据 data_rate_mbps 和 LPDDR WCK 比率推导；核对显式 nCK 对应的实际时间 |
| `tick_multiplier` | 模拟 tick 与 CK 的比例 | 谨慎修改；会影响所有 nCK 的解释 | 一般保持基准值：修改会改变 tick 时间及 nCK→tick 的换算；需同时核对注入、PHY 和每 tick 热系数 |
| `channels` | 每个 stack 的 channel 数 | 可修改；需与 profile/容量一致 | 可修改组织主参数；会自动影响容量和默认位宽；需核对映射、事务、物理布局及协议范围 |
| `pseudo_channels` | 每个 channel 的 PC/SC 数 | HBM 称为 PC，LPDDR 称为 subchannel | 可修改组织主参数；会自动影响容量和默认位宽；需核对映射、事务、物理布局及协议范围 |
| `sids` | 每个 PC 下独立寻址的 SID 数量 | 设为 auto 时，HBM 按 4/8/12/16Hi→1/2/3/4 推导，LPDDR 为 1；显式正整数表示固定的研究组织 | HBM 一般设为 auto，根据 stack_height 推导；LPDDR 保持为 1；显式整数表示固定组织，需核对容量和映射 |
| `ranks` | 每 PC/SC/SID 下的软件 rank 维度 | HBM 通常为 1；非 1 是研究扩展，影响容量 | HBM 一般保持 1；LPDDR 可研究 Rank 数，联动容量、映射、共享接口与功耗口径 |
| `bank_groups` | 每个 PC/SC、SID、rank 下的 BG 数 | 取值与标准有关；REFdb 要求可配对 | 可修改组织主参数；需核对容量、BG Timing、刷新/RFM；LPDDR6 REFdb 需合法配对 |
| `banks_per_group` | 每个 BG 的 bank 数 | 取值与标准有关 | 可修改组织主参数；需核对容量、BG Timing、刷新/RFM；LPDDR6 REFdb 需合法配对 |
| `rows`、`columns` | 每个 Bank 的行数、每行的事务槽数 | 行容量为 columns × transaction_bytes；外部原始 column 地址需先换算 | 可修改 rows/columns；容量和 density 会自动变化；需同时核对事务大小、地址范围、物理映射和刷新依据 |
| `full_stack_model` | 是否采用完整 stack 组织口径 | 声明/审计标签；当前不参与容量计算、地址映射或调度，也不会自动改变模型组织 | 一般保持所选基准；修改只会改变 resolved config 中的记录值，不等同于 stack_count>1；实际组织由 organization 决定 |

<a id="appendix-a-3"></a>

### 3.3 Controller、映射和多 Stack

| 配置键 | 含义 | 可否自定义/注意事项 | 修改建议 / 联动项 |
|---|---|---|---|
| `read_buffer_size`、`write_buffer_size` | 读写队列深度 | 可修改；会影响反压和排队 | 可单独调整队列/分发能力；观察反压、延迟和资源开销，不会自动改变 DRAM Timing |
| `priority_buffer_size` | 维护/控制队列深度 | 可修改 | 可单独调整队列/分发能力；观察反压、延迟和资源开销，不会自动改变 DRAM Timing |
| `write_high_watermark`、`write_low_watermark` | 写模式切换水位 | 可；必须满足 `0 <= low < high <= 1` | 联动修改：write_low_watermark 与 write_high_watermark 必须满足 low < high；结合 write_buffer_size 解读 |
| `scheduler` | fcfs/frfcfs | 可 | 可从 fcfs/frfcfs 中选择已有策略；新增名称须有对应代码实现 |
| `row_policy` | open_page/closed_page/closed_cap | 可 | 可从 open_page/closed_page/closed_cap 中选择已有策略；closed_cap 需配套设置 row_policy_cap |
| `row_policy_cap` | closed_cap 列访问上限 | 可 | 条件项：仅研究 closed_cap 时调整，并与 row_policy 配套 |
| `addr_mapping` | default/RoBaRaCoCh/ChRaBaRoCo/RoCoRaBaCh | 可；改变局部性 | 可从已有映射策略中选择；组织改变后应核对地址落点，比较性能时固定映射 |
| `channel_mapper` | decoded/round_robin/xor | 可；公平比较需固定 | 可从已有映射策略中选择；组织改变后应核对地址落点，比较性能时固定映射 |
| `single_controller` | 单控制器独立实验 | 局部控制器对照实验。**与 channels>1 组合时语义不一致**：该路径使用完整 spec 直接构造单个 Controller，绕过 `MemorySystem::make_channel_spec` 的 channel 本地化。因此，`Controller::flat_bank()` 会把全局 channel 维度也计入，导致仿真机器与报告所列容量对应的机器不同。引擎仅发出警告（`src/stats/result.cpp`），不会拦截。 | 联动修改：明确局部验证范围；核对 channels、完整系统配置及响应接口限制。正式带宽实验使用默认 MemorySystem；必须使用单控制器时，将 channels 设为 1 |
| `stack_count` | 独立 stack 数 | 可；主动模型会实际复制端点和 image | 可修改系统规模；联动调整总容量、总带宽、工作集及每个实例的后端和输出文件 |
| `stack_mapping` | interleaved/blocked | 可 | 可选择已有策略；interleaved 需配套设置 stack_interleave_bytes，blocked 按容量分区；核对各实例的地址范围 |
| `stack_interleave_bytes` | stack 条带大小 | 可；必须为 line_size 的整数倍 | 联动修改：stack_mapping=interleaved 时使用，且必须为 line_size 的整数倍 |
| `stack_ingress_buffer_size` | 每个 stack 的系统入口队列深度 | 可 | 可单独调整队列和分发能力；观察反压、延迟及资源成本，不会自动改变 DRAM Timing |
| `stack_dispatch_width` | 每个 stack 每 tick 从入口队列分发到 controller 的 DRAM transaction 上限 | 可；宽栈饱和实验需按 `transaction_bytes / tick_duration` 核对入口上限 | 可单独调整系统入口分发能力；默认值 4 对 HBM3/HBM4 可能先成为带宽瓶颈，不会自动改变 DRAM Timing |
| `stack_qos_policy` | fcfs/strict_priority | 可；数字越大，优先级越高 | 可从 fcfs/strict_priority 中选择；进行优先级实验时，还需确保输入请求携带不同的 priority |
| `response_delivery_mode` | disabled/host/transaction/both | CLI trace 可自动推导；single_controller 不支持 | 可选择响应模式；需配套两类响应 trace、队列容量及外部消费循环 |
| `host_response_queue_capacity` | HostResponse 队列容量 | 0 表示无限；队列满时会对 completion 施加反压 | 可调整容量；0 表示无限，有限容量的队列需由调用方持续消费对应响应；结合 response_delivery_mode 设置 |
| `transaction_response_queue_capacity` | TransactionResponse 队列容量 | 0 表示无限；队列满时会对 completion 施加反压 | 可调整容量；0 表示无限，有限容量的队列需由调用方持续消费对应响应；结合 response_delivery_mode 设置 |

<a id="appendix-a-4"></a>

### 3.4 PHY/DFI

| 配置键 | 含义 | 可否自定义/注意事项 | 修改建议 / 联动项 |
|---|---|---|---|
| `mem_phy_mode` / `phy_mode` | direct/behavioral | 可；正式 full-stack 实验使用 behavioral | 可单独选择 direct/behavioral 进行对照；核对流水线、初始化和 DFI 的生效范围 |
| `phy_protocol` / `[phy] protocol` | auto/hbm/lpddr | 必须与选定的协议族匹配；不是自定义适配器名称 | 一般保持 hbm/lpddr，或使用 auto；必须与 standard 匹配，不能填写尚未实现的适配器 |
| `dfi_version` | DFI 目标标签 | 可；不代表自动具备合规能力 | 审计标签：可根据实际依据修改；仅修改名称不会自动生成参数、算法或合规能力 |
| `phy_command_fifo_depth` | 命令 FIFO 深度 | 可；需结合 command pipeline 和吞吐量解读 | 可调整，behavioral 模式下生效；需结合 phy_command_pipeline_cycles 解读占用情况，FIFO 深度不等于 CA 服务率 |
| `phy_write_fifo_depth` | 写数据 FIFO 深度 | 可 | 可调整，behavioral 模式下生效；结合写数据流水线、写时延和注入压力观察反压 |
| `phy_read_fifo_depth` | 读返回 FIFO 深度 | 可 | 可调整，behavioral 模式下生效；结合读返回流水线、读时延和完成消费情况观察反压 |
| `[phy] command_pipeline_cycles` | 命令流水线延迟，nCK | 可；canonical key 为 `phy_command_pipeline_cycles`；DFI 侧对应 Command clock cycles，仅在 matched ratio 下与 nCK 等值 | 一般保持基准值；behavioral 模式研究可调整，并与命令 FIFO、tick_multiplier 一起核对；该值不代表独立的 CA token-rate |
| `[phy] write_data_pipeline_cycles` | 写数据流水线延迟，nCK | 可；canonical key 为 `phy_write_data_pipeline_cycles`；对应 DFI tphy_wrdata/tphy_wrlat | 一般保持基准值；这是 behavioral 模式下的附加延迟，需配套核对 FIFO、DFI 和 nCL/nCWL，避免将其误认为 DRAM 本体延迟 |
| `[phy] read_return_pipeline_cycles` | 读返回流水线延迟，nCK | 可；canonical key 为 `phy_read_return_pipeline_cycles`；对应 DFI tphy_rdlat（上限值） | 一般保持基准值；这是 behavioral 模式下的附加延迟，需配套核对 FIFO、DFI 和 nCL/nCWL，避免将其误认为 DRAM 本体延迟 |
| `[phy] reset_cycles` | reset 持续时间，nCK | 可调整，需校准；canonical key 为 `phy_reset_cycles`；DFI 只定义 `dfi_init_start/complete` 握手，不规定该时长 | 一般保持基准值，或根据 PHY 资料校准；behavioral 模式下生效，并与 auto_train、tick_multiplier 联动 |
| `[phy] initialization_cycles` | init 持续时间，nCK | 可调整，需校准；canonical key 为 `phy_initialization_cycles`；同上，属于项目定义的行为级时长 | 一般保持基准值，或根据 PHY 资料校准；behavioral 模式下生效，并与 auto_train、tick_multiplier 联动 |
| `[phy] training_cycles` | training 持续时间，nCK | 可调整，需校准；canonical key 为 `phy_training_cycles`；同上；DFI 4.0 起训练为 optional | 一般保持基准值，或根据 PHY 资料校准；behavioral 模式下生效，并与 auto_train、tick_multiplier 联动 |
| `[phy] auto_train` | true 表示经过训练；false 表示跳过训练，但仍经过复位和初始化 | 可调整；canonical key 为 `phy_auto_train` | 可选择行为；仅影响 behavioral 模式下的训练流程。false 不会跳过复位和初始化，也不能替代 LPDDR WCK 训练开关 |
| `dfi_phase_count` | DFI beat phase 数 | 0 表示自动派生 | 一般保持 0，由系统自动派生；显式设置时需与事务大小、协议和 DFI beat 组织配套；不能使用 auto 字符串 |
| `dfi_data_lane_bytes` | 每 beat byte | 0 表示派生 | 一般保持 0 自动派生；显式值与事务大小、协议和 DFI beat 组织配套；不使用 auto 字符串 |
| `dfi_read_latency_nck`、`dfi_write_latency_nck` | DFI 读写延迟 | 可调整，需有 PHY/profile 依据 | 一般保持基准值或使用默认推导值；显式设置 DFI 读写延迟时，需与 nCL/nCWL 及 PHY 流水线一起校准 |

上表已标明 canonical key；长名称和短名称指向同一字段，在配置中任选一种写法即可。

配置和默认 PHY 记录的 `dfi_version=6.0.1`；HBM3 验证夹具是例外，记录为项目语义标签 `hbm3_project_behavioral`（DFI 6.x 已移除 HBM3 支持）。该字段用于标注来源，不是版本功能开关。
`dfi_phase_count` 仍用于事件 phase 取模；已移除的适配器内部 `dfi_phases` 已无消费者，
因此不能将其删除理解为取消相位配置。signal-like CSV 保留项目沿用的名称，
其中的 `dfi_cs_n/dfi_reset_n/dfi_wrdata_mask` 等字段不等同于规范中的
`dfi_cs/dfi_reset/dfi_wrdata_dbi_mask` 端口；address/bank/cke/odt 也不属于规范的 CA packing。

<a id="appendix-a-5"></a>

### 3.5 Refresh、RFM、低功耗和协议模式

| 配置键 | 含义 | 说明 | 修改建议 / 联动项 |
|---|---|---|---|
| `refresh_policy` | per_bank/all_bank | 项目枚举。HBM 侧的 per_bank 对应标准 REFpb（JESD270-4A 定义了该命令）；LPDDR6 标准只有 REFab/REFdb，没有 REFpb，per_bank 实际选择的是 REFdb 双 Bank 刷新 | 可选择已有刷新策略；需与 supports_refresh、nRFC/nRFCpb、nREFI/nREFIpb 及 LPDDR6 REFdb 配套 |
| `refresh_temperature_mode` / `--refresh-temperature` | normal/high/extended | 刷新温度模式 | 联动修改温度档、倍率、nREFI/nREFIpb；修改 thermal_ambient_c 不会自动选择该档位 |
| `refresh_high_temp_multiplier` | 高温刷新频率倍率，正整数 | 值越大，刷新间隔越短；需与器件温度档核对 | 联动修改温度档、倍率、nREFI/nREFIpb；修改 thermal_ambient_c 不会自动选择该档位 |
| `refresh_postpone_limit` | 最大延后量 | 策略参数 | 可调整刷新策略；三项参数共同约束维护调度，需与 refresh_policy 和刷新间隔一起验证 |
| `refresh_pullin_limit` | 最大提前量 | 策略参数 | 可调整刷新策略；三项参数共同约束维护调度，需与 refresh_policy 和刷新间隔一起验证 |
| `refresh_credit_limit` | refresh credit 上限 | 策略参数 | 可调整刷新策略；三项参数共同约束维护调度，需与 refresh_policy 和刷新间隔一起验证 |
| `rfm_policy` | per_bank/all_bank | RFM 作用域 | 联动修改：supports_rfm、触发阈值、递减量、RFM 范围及 nRFMab/nRFMpb |
| `rfm_act_threshold` | ACT 累计触发阈值 | 研究/器件参数，需校准 | 联动修改：supports_rfm、触发阈值、递减量、RFM 范围及 nRFMab/nRFMpb |
| `rfm_decrement` | RFM 后计数下降量 | 研究/器件参数，需校准 | 联动修改：supports_rfm、触发阈值、递减量、RFM 范围及 nRFMab/nRFMpb |
| `low_power_mode` / `--low-power` | off/power_down/self_refresh | 低功耗策略 | 联动修改低功耗模式及进入、退出延迟；分别验证控制器空闲策略和 PHY 显式低功耗序列 |
| `low_power_entry_cycles` | 空闲进入阈值，nCK | 控制器策略；不等同于 DFI 侧的 `dfi_lp_ctrl_req`/`dfi_lp_data_req` 握手 | 联动修改低功耗模式及进入、退出延迟；分别验证控制器空闲策略和 PHY 显式低功耗序列 |
| `low_power_exit_cycles` | power-down 退出延迟，nCK | 需有 profile 依据 | 联动修改低功耗模式及进入、退出延迟；分别验证控制器空闲策略和 PHY 显式低功耗序列 |
| `self_refresh_exit_cycles` | self-refresh 退出延迟，nCK | 需有 profile 依据 | 联动修改低功耗模式及进入、退出延迟；分别验证控制器空闲策略和 PHY 显式低功耗序列 |
| `lpddr_efficiency_mode` | normal/static/dynamic | LPDDR 模式 | 可选择已有模式；需结合 LPDDR 标准、速率和保护模式检查实际生效的 Timing |
| `lpddr_dvfs_mode` | nominal/low/disabled | LPDDR DVFS/低速流程枚举；low 不会自动等同于 JEDEC DVFSL timing | 联动修改：low 档的 data_rate_mbps 应与 lpddr_low_data_rate_mbps 匹配；只有速率不超过 3200 Mb/s 时才使用 JEDEC DVFSL timing/nACU 列，超过范围则回退到 non-DVFSL 列；核对 WCK 训练与 nDVFS |
| `lpddr_wck_mode` | `cas_sync`/`always_on` | LPDDR WCK；`burst_sync` 仅为保留的枚举占位值，解析器会拒绝，不能用于实验配置 | 可选择 cas_sync/always_on；需联动 nCAS、nWCK2CK、nWCKPST 和训练；不支持 burst_sync |
| `hbm_link_crc_mode` / `--hbm-link-crc`、`hbm_link_crc_bits_per_request` / `--hbm-link-crc-bits` | HBM CRC 模式及开销 | 项目合成的研究项：JESD270-4A 未定义 CRC 和 retry，标准链路保护方式为 parity（APAR/AERR、DPAR/DERR）；不得将其作为 HBM 标准特性引用 | 联动修改 CRC 模式及位数；当前 crc16 模式可在位数为 0 时补为 16；不能通过任意字符串新增 CRC 算法 |
| `hbm_ras_metadata_bits_per_request` / `--hbm-ras-metadata-bits`、`hbm_ecc_bits_per_request` / `--hbm-ecc-bits` | HBM 接口 metadata | HBM 专用 | 可用于研究接口开销；需配套协议保护开关，并检查通用与专用位数的最终记账；不等同于 payload ECC |
| `hbm_link_retry_enabled` / `--hbm-link-retry` | HBM retry 入口 | 项目合成的研究项；标准不包含重试或重放机制 | 一般保持基准设置；研究重试时需结合 CRC、nLINKRETRY 和相关控制序列一起验证 |
| `lpddr_link_protection` | LPDDR link protection | LPDDR 专用 | 联动修改各保护/DBI 开关及对应的 bits 字段和协议模式；LPDDR6 标准/设备模式下不能与 DBI 同时启用；不自动等同于 payload 纠错 |
| `lpddr_dbi_enabled` / `--lpddr-dbi`、`lpddr_dbi_bits_per_request` / `--lpddr-dbi-bits` | DBI 及开销 | LPDDR 专用 | 联动修改各保护/DBI 开关及对应的 bits 字段和协议模式；LPDDR6 标准/设备模式下不能与 link protection/link ECC 同时启用；不自动等同于 payload 纠错 |
| `lpddr_link_ecc_enabled` / `--lpddr-link-ecc`、`lpddr_link_ecc_bits_per_request` / `--lpddr-link-ecc-bits` | link ECC | LPDDR 专用 | 联动修改各保护/DBI 开关及对应的 bits 字段和协议模式；LPDDR6 标准/设备模式下不能与 DBI 同时启用；不自动等同于 payload 纠错 |
| `lpddr_ca_parity_enabled` / `--lpddr-ca-parity`、`lpddr_ca_parity_bits_per_command` / `--lpddr-ca-parity-bits` | CA parity | LPDDR 专用 | 联动修改各保护/DBI 开关及对应的 bits 字段和协议模式；不自动等同于 payload 纠错 |
| `metadata_bits_per_request`、`ecc_bits_per_request` | 通用接口开销 | 影响 interface bandwidth | 可研究接口开销；配套协议保护开关，检查通用与专用位数的最终记账；不等于 payload ECC |

能力开关和 profile 专用字段如下。这些字段可以自定义，但多数属于标准/profile 身份的一部分，
用于对照实验时也必须记录，不能只记录 timing：

| 配置键 | 含义/允许口径 | 修改建议 / 联动项 |
|---|---|---|
| `supports_refresh`、`supports_rfm`、`supports_ecc` | refresh、RFM/PRAC、ECC 能力总开关 | 一般保留标准能力；分别配套刷新策略、RFM 策略和接口 ECC；研究关闭能力时须记录，payload ECC 另行配置 |
| `hbm_full_32_channel_stack` | 是否采用 HBM4 32-channel full-stack 组织 | 声明/审计标签；当前不参与容量计算、地址映射或调度，也不会自动改变模型组织 | 一般保持所选基准；修改后只影响 resolved config 中的记录值，不会自动设置 channels/SID/rows；实际组织由 organization 决定 |
| `hbm_sid_interleave` | 列命令时序约束（nCCD）的作用范围：SID 域或 pseudo-channel；并决定 nCCDR 取 nCCDS+1 还是 nCCDS | 不适用于 LPDDR；HBM 可用于研究。修改后会同时改变命令时序约束的作用域和 nCCDR 取值，需配套核对时序表与命令序列 |
| `hbm_pc_interleave` | 声明标签；当前不控制地址映射或调度 | 声明/审计标签；当前不参与容量计算、地址映射或调度，也不会自动改变模型组织。修改后只影响 resolved config 中的记录值 |
| `hbm_edge_pairing`、`hbm_strict_edge_pairing` | 是否启用普通/严格 HBM 边沿配对 | 一般保持基准设置；需配套严格开关、tick_multiplier 和命令验证，不能仅修改标签来启用新规则 |
| `hbm_edge_pairing_matrix` | pairing 规则标签；实际约束由 Controller/validator 执行 | 一般保持基准标签；需与对应的实际能力/模式开关一致，不能将名称视为可插入的新算法 |
| `hbm_sid_mapping` | SID 映射策略标签 | 一般保持基准标签；需与对应的实际能力/模式开关一致，不能将名称视为可插入的新算法 |
| `hbm_ras_policy` | HBM RAS 行为策略标签 | 一般保持基准标签；需与对应的实际能力/模式开关一致，不能将名称视为可插入的新算法 |
| `hbm_ecc_scheme` | HBM ECC 方案标签 | 一般保持基准标签；需与对应的实际能力/模式开关一致，不能将名称视为可插入的新算法 |
| `lpddr_dual_bank_refresh` | 是否启用 LPDDR6 REFdb dual-bank refresh | 一般保持标准基准；需与 refresh_policy、BG/Bank 配对及 REFdb Timing 联动 |
| `lpddr_wck_ratio` | WCK:CK 项目内部比率；须按目标标准模式校准 | 一般保持基准；LPDDR5 支持 2/4，LPDDR6 当前只支持 2；需与 data_rate_mbps、tCK 和 burst Timing 联动 |
| `lpddr_wck_training_mode` | startup/dvfs/cas-sync 等训练策略标签 | 一般保持基准；当前会根据包含 dvfs/DVFS/retrain/Retrain 的字符串判断是否重训练，需配套 training_required 和 DVFS |
| `lpddr_wck_training_required` | 启动或 DVFS 后是否要求 WCK training | 联动修改训练模式、nWCKTRAIN、DVFS 和控制序列；不等同于 phy_auto_train |
| `lpddr_dvfs_transition_policy` | DVFS 转换许可策略标签 | 一般保持基准标签；需与对应的实际能力/模式开关一致，不能将名称视为可插入的新算法 |
| `lpddr_low_data_rate_mbps` | 低速分支数据率 | 联动修改：low 档的 data_rate_mbps 应与 lpddr_low_data_rate_mbps 匹配；只有速率不超过 3200 Mb/s 时才进入 JEDEC DVFSL timing/nACU 表列；4267 等高于 DVFSL 范围的研究点使用 non-DVFSL 列；核对 WCK 训练与 nDVFS |
| `lpddr_low_power_state_policy` | 低功耗状态策略标签 | 一般保持基准标签；需与对应的实际能力/模式开关一致，不能将名称视为可插入的新算法 |
| `lpddr_mode_register_profile` | mode register profile 标签 | 一般保持基准标签；需与对应的实际能力/模式开关一致，不能将名称视为可插入的新算法 |
| `lpddr_link_protection_mode` | link protection 模式长名称 | 一般保持基准标签；需与对应的实际能力/模式开关一致，不能将名称视为可插入的新算法 |

`address_mapping` 是 `addr_mapping` 在配置文件中的别名。
在主配置或 `[override]` 中直接写 `note=` 会被当作未知键拒绝。自包含配置应使用
`parameter_reference`，并保留机器可读的来源标签 `timing_override_source`。

<a id="appendix-a-6"></a>

### 3.6 Timing 参数

以下 canonical key 均可通过 profile 或配置覆盖。这里同时说明 JEDEC 风格的含义和
项目当前的实际用法；两者不完全一致时，以“项目实现”列为准。
首次修改时，请先查看 [3.6.12：Timing 修改操作清单](#timing-editing)，再查阅下方参数字典。

#### 3.6.1 参考依据与声明边界

标准文献范围及数值校准限制见[审计：参考材料](审计.md#references)。
以下“项目实现”说明实际建模语义。不能仅凭参数名称认定数值已按厂家资料校准。

#### 3.6.2 单位、换算和读取规则

- `n*` 字段均以 nCK 为单位保存；Controller 内部等待的 tick 数为 `nCK × tick_multiplier`；
- `tCK_ps` 表示一个 CK 周期的皮秒数；`ns` 输入换算为
  `ceil(ns × 1000 / tCK_ps)`；输入 `us` 时，换算公式为 `ceil(us × 1,000,000 / tCK_ps)`；
- “最短间隔”是指前一条命令在 tick `t` 发出后，后一条命令最早可在 `t + nCK参数 × tick_multiplier` 发出；
- `nREFI/nREFIpb` 表示周期性维护的调度间隔；其他大多数参数表示命令合法性约束或完成延迟；
- 只有在 profile、配置和 CLI 的覆盖都完成后，才执行 `finalize_spec()`；最终值必须通过
  `--dump-timing-table` 查看，不能只查看某一份 profile；
- 来源应根据依据标记为 `jedec`、`vendor`、`external_reference`、`derived` 或 `research_default`。只要目标器件的依赖参数仍采用
  research default，就不能声称已完成器件级校准。

#### 3.6.3 时钟、Burst 和 CAS 延迟

| 参数 | JEDEC 风格含义 | 项目当前实现/公式 | 适用与校准影响 | 修改建议 / 联动项 |
|---|---|---|---|---|
| `tCK_ps` | CK 周期，是所有基于时间的约束的换算基准 | ns/us 覆盖值先按该值向上换算；调度时再乘以 `tick_multiplier` | 更改速度档时，应由主输入推导该值，再展开时间项；若该值错误，所有延迟和带宽时间基准都会按比例受影响 | 通常不手动填写；省略或设为 auto 时，根据 data_rate_mbps 和 LPDDR WCK 比率推导；核对显式 nCK 对应的实际时间 |
| `nBL` | burst 占用的 CK 数，即列总线数据窗口 | 用于计算 `read_latency=nCL+nBL`、写恢复 `nCWL+nBL+nWR`、同类 RD/WR 间隔和 DFI beat 完成时间；不逐 beat 模拟 DQ 电气波形 | LPDDR6 BL24、WCK:CK=2 时为 6 CK，不会因低速档而变为 4；不等于 BL 编码值 | 通常保留基准值；开展显式研究时，联动核对速率、burst/事务、DFI 和读写换向组合；不会自动补齐其他显式 Timing |
| `nCL` | Read Latency/CAS read latency：从读命令到首批有效读数据的延迟 | 读完成延迟简化为 `nCL+nBL`；LPDDR RD→WR 还使用 `nCL+nBL+2-nCWL` | 与 speed-bin、mode 和 vendor 有关；增大通常会提高读延迟并拉长读写换向时间 | 通常保留基准值；开展显式研究时，联动核对速率、burst/事务、DFI 和读写换向组合；不会自动补齐其他显式 Timing |
| `nCWL` | Write Latency/CAS write latency：从写命令到写数据的延迟 | WR→PRE 使用 `nCWL+nBL+nWR`；WR→RD 使用 `nCWL+nBL+nWTRS`；PHY 默认写延迟也可由此推导 | 与 speed-bin、mode 和 vendor 有关；影响写操作完成后何时可预充，以及总线换向 | 通常保留基准值；开展显式研究时，联动核对速率、burst/事务、DFI 和读写换向组合；不会自动补齐其他显式 Timing |

#### 3.6.4 激活、保持和预充

| 参数 | JEDEC 风格含义 | 项目当前实现/作用域 | 校准影响 | 修改建议 / 联动项 |
|---|---|---|---|---|
| `nRCDRD` | ACT 到 RD 的最短 RAS-to-CAS delay | 同一 bank 内的 ACT/ACT1→RD/RDA；LPDDR 从 ACT1 序列起点设置绝对 gate。ACT2 无论在 `nAADMin..nAADMax` 的哪一拍发出，都不会重置或缩短该 gate | 值过小会允许在行激活完成前读数据；值过大会增加 row miss 读延迟 | 通常保留基准值；可单独开展敏感性实验，并核对 tCK、ACT 序列以及目标 RL/WL 和组织依据 |
| `nRCDWR` | ACT 到 WR 的最短 delay | 同一 bank 内的 ACT/ACT1→WR/WRA；LPDDR 同样从 ACT1 起点设置绝对 gate | 主要影响 row miss 写延迟和写队列排空时间 | 通常保留基准值；可单独开展敏感性实验，并核对 tCK、ACT 序列以及目标 RL/WL 和组织依据 |
| `nRP` | 单 bank PRE 到下一次 ACT 的 row precharge time；LPDDR6 文本对应 `tRPpb` | Bank scope PREpb→ACT/ACT1；bank 的 `next_act` gate 也由它更新 | 影响 row conflict 代价；不能用平均值替代目标密度/速度档表 | 联动修改：nRAS、nRP、nRC；未显式指定 nRC 时补推和，另核对 nRPab |
| `nRPab` | all-bank PRE 到下一次行访问的恢复时间；JESD209-6 第 213 页明确规定 `tRPab > tRPpb` | PREab 后更新所有 bank 的 `next_act`；值为 0 时回退到 `nRP` | 影响 all-bank refresh 或模式切换前后的全局停顿 | 通常保留基准值；与 nRP、全 Bank 预充和刷新一起核对；修改 nRP 不会自动同步此项 |
| `nRAS` | ACT 后该行必须保持激活的最短时间 | Bank scope 的 ACT/ACT1→PREpb，防止过早关闭行 | 必须与 `nRC/nRP` 一致；值过小会破坏行恢复，值过大会降低 closed-page 灵活性 | 联动修改 nRAS、nRP、nRC；未显式指定 nRC 时补推其值，并另行核对 nRPab |
| `nRC` | 同一 bank 两次 ACT 之间的最短 row cycle | Bank scope 的 ACT/ACT1→下一次 ACT/ACT1；必须满足 `nRC >= nRAS+nRP`，未显式指定时可根据依赖推导 | 决定 row cycle 的最短间隔；配置后应检查派生值是否一致 | 通常不显式覆盖；依赖项变化时可补推为 nRAS+nRP；显式值须≥该和值，不支持 auto |
| `nRTP` | RD 到 PRE 的最短 read-to-precharge 间隔 | Bank scope 的 RD→PREpb；自动预充也受该 gate 控制 | 影响 RDA/closed-page 和读后快速换行 | 通常保留基准值；研究时与 nBL、行策略和自动预充边界一起验证 |
| `nWR` | 最后写数据到 PRE 之间的 write recovery 时间 | 项目采用的组合约束为 `nCWL+nBL+nWR`，而不是从 WR 命令起单独等待 `nWR` | 是写路径的关键参数；设置错误会导致写数据尚未恢复就预充，或造成不必要的停顿 | 通常保留基准值；联动核对 nCWL+nBL+nWR 写恢复组合；修改此项不会重算前两项 |

#### 3.6.5 列命令间隔和读写换向

| 参数 | JEDEC 风格含义 | 项目当前实现/作用域 | 校准影响 | 修改建议 / 联动项 |
|---|---|---|---|---|
| `nCCDS` | different bank group 的 short tCCD；JESD270-4A 表 6 用于跨 BG 的 WR→WR 和通常的 RD→RD | HBM Sid、LPDDR Rank scope 的 RD→RD、WR→WR 最短间隔 | 决定跨 BG 列并行度；数值越大，可持续列吞吐越低 | 一般保留基准；联动核对 short/long/different-SID 作用域与 nBL；各项不会自动互相推导 |
| `nCCDL` | same bank group 的 long tCCD；JESD270-4A 表 6 用于同 BG 的 RD→RD/WR→WR | BankGroup scope 的 RD→RD、WR→WR | same-BG 压力场景的关键瓶颈，应与 `nCCDS` 分开验证 | 一般保留基准；联动核对 short/long/different-SID 作用域与 nBL；各项不会自动互相推导 |
| `nCCDR` | HBM 跨 SID 连续读的特殊间隔；JESD270-4A 表 108 注 17 规定它在该场景替代 `tCCDS` | `TimingConstraint::sibling` 只对同一 PC 的 different SID 施加 `nCCDR`；same SID 不受该项约束，但两类都仍受 PC 的 `nBL` 总线占用约束 | 数值与频率为 vendor-specific；已有 same/different SID 边界测试锁定作用域 | 一般保留基准；联动核对 short/long/different-SID 作用域与 nBL；各项不会自动互相推导 |
| `nRTW` | Read-to-Write bus turnaround | HBM PseudoChannel 的 RD/RDA→WR/WRA 直接使用此项；LPDDR 使用 `nCL+nBL+2-nCWL` 组合式 | 影响读写混合流量；对纯读或纯写场景不敏感 | 通常保留基准值；联动核对 nCL、nCWL、nBL 及 same/different-BG 换向，并逐场景验证 |
| `nWTRS` | Write-to-Read short turnaround | HBM/LPDDR 当前主要使用 `nCWL+nBL+nWTRS` 组合式 | 是 different-BG/短换向的基准；增大会延长写切读的空窗 | 通常保留基准值；联动核对 nCL、nCWL、nBL 及 same/different-BG 换向，并逐场景验证 |
| `nWTRL` | Write-to-Read long turnaround | HBM 和 LPDDR 均在 BankGroup scope 对 same-BG WR/WRA→RD/RDA 施加 `nCWL+nBL+nWTRL`；更松 scope 仍使用 `nWTRS` | same/different BG 必须分场景验证；不能用一个平均 WTR 值代替 | 一般保留基准；联动 nCL/nCWL/nBL 与 same/different-BG 换向，逐场景校验 |

#### 3.6.6 激活间隔和窗口

| 参数 | JEDEC 风格含义 | 项目当前实现/作用域 | 校准影响 | 修改建议 / 联动项 |
|---|---|---|---|---|
| `nRRDS` | different BG 的短 ACT-to-ACT 间隔 | HBM PseudoChannel、LPDDR Rank scope 的连续 ACT/ACT1 | 控制跨 BG bank-level parallelism | 一般保留基准；联合检查激活间隔与四激活窗口，nFAW 不会按修改后的 nRRD 自动生成 |
| `nRRDL` | same BG 的长 ACT-to-ACT 间隔 | BankGroup scope 的连续 ACT/ACT1；部分 RFM/REFdb fallback 也引用它 | same-BG 激活压力越高越敏感 | 一般保留基准；联合检查激活间隔与四激活窗口，nFAW 不会按修改后的 nRRD 自动生成 |
| `nFAW` | Four Activate Window：滚动窗口内最多允许四个占用事件；HBM4 包含 ACT/PER BANK REFRESH，LPDDR6 包含 ACT/REFdb | TimingEngine 在 activation scope 内记录 ACT/ACT1/REFpb/REFdb；第 5 个事件必须等最早的事件离开窗口 | JESD270-4A 表 108 注 10 和 JESD209-6 第 212 页均明确规定“最多四个”；必须通过窗口测试验证，不能简化为普通的相邻间隔 | 通常保留基准值；同时检查激活间隔和四激活窗口；修改 nRRD 后不会自动生成 nFAW |
| `nAADMin` | ACT1→ACT2 最早发出边界 | Bank 进入 activating 状态后，若在 `ACT1+nAADMin` 之前发出 ACT2，命令会被拒绝；当前默认值 1 nCK 表示项目的命令执行粒度 | 该值不代表厂商引脚参数；如有更精确的命令总线规则，应据此替换 | 联动修改：最早边界≤最晚 deadline；同时核对 ACT1/ACT2 和 nRCDRD/nRCDWR，二者不能互换 |
| `nAADMax` | LPDDR6 ACT1→ACT2 最晚 deadline；ACT2 须在 tAAD 窗口内发出 | ACT2 相对 ACT1 的偏移窗口为 `[nAADMin,nAADMax]` nCK，换成 tick 后包含两端点；deadline 到达时优先服务，超时显式报错；同一 rank 的下一个 ACT1 要等待 ACT2 | 别名 `nAAD`/`tAAD_ns` 映射到该最大值；Ramulator 差分也用该项对齐 | 联动修改：最早边界≤最晚 deadline；配套 ACT1/ACT2 和 nRCDRD/nRCDWR，二者不能互换 |

#### 3.6.7 LPDDR WCK、CAS 和命令间隔

LPDDR6 BL24 下，不同 BG 之间的列命令间隔 `nCCDS=6`；同 BG 的 `nCCDL` 按 Table 382
中的速率上界分档：≤6400→6、≤8533→8、≤10667→10、≤12800→12 CK。
速率超过 12800 Mb/s 时，保留 12 CK 作为研究回退值，并标记为 research_default。不能声称该值已有标准依据。
此规则不表示支持 BL48 的全部模式，也不会自动校准 RL/WL、WCK training 或 DVFS。

| 参数 | JEDEC 风格含义 | 项目当前实现 | 适用与边界 | 修改建议 / 联动项 |
|---|---|---|---|---|
| `nWCK2CK` | WCK 与 CK 同步后，到 WCK/数据命令可用的等待时间 | CAS_RD/CAS_WR/WCK sync 后设置 `wck_ready_at`；always-on 模式下通常为 0 | 适用于 LPDDR5/6；影响按需 WCK 模式下的首次访问延迟 | 通常保留基准值；联动核对 lpddr_wck_mode、WCK 同步窗口和 nBL，并按启用场景验证 |
| `nWCKPST` | WCK postamble/同步有效窗口的结束位置 | 决定 `wck_active_until`；读写完成路径也会将其计入 WCK 活跃窗口 | 当前模拟的是行为级窗口，不是真实波形 | 通常保留基准值；联动核对 lpddr_wck_mode、WCK 同步窗口和 nBL，并按启用场景验证 |
| `nCAS` | CAS_RD/CAS_WR 到实际 RD/WR 之间的间隔 | Bank scope 下的 CASRD→RD/RDA、CASWR→WR/WRA；并与 `nWCK2CK` 一起确定数据命令的最早发出时间 | `cas_sync` 模式下是关键参数；`always_on` 模式下可为 0；`burst_sync` 尚未实现，使用时会 fail-fast | 通常保留基准值；联动核对 lpddr_wck_mode、WCK 同步窗口和 nBL，并按启用场景验证 |
| `nCS` | 与 chip-select/命令选择相关的最短间隔 | 当前保留在 TimingTable、配置和审计输出中，尚未实现为独立的 command constraint | 若研究需要 CS bus 精度，应增加对应的 scope/命令对测试；仅修改数值无法获得该精度 | 通常保留基准值；当前没有独立命令约束，修改数值不能提高 CS 总线精度 |
| `nPPD` | 标准中表示 precharge-to-precharge 或相关命令的最小间隔 | HBM 在 PseudoChannel scope、LPDDR 在 Channel scope 下，对连续 PRE/PREpb/PREab 命令施加独立 gate；`nRP/nRPab` 仍约束 PRE→ACT | 已可执行；需结合 PRE 命令类型及 scope 边界校准 | 通常保留基准值；结合 PRE 命令类型及 nRP/nRPab 校准；独立的预充间隔不能替代 PRE→ACT 约束 |
| `nWCKSYNC` | WCK sync 后到普通 RD/WR 的恢复时间 | PseudoChannel scope 下 WCKSYNC→RD/WR 的间隔 | LPDDR 行为级同步检查；同时受 WCK ready window 约束 | 通常保留基准值；联动核对 lpddr_wck_mode、WCK 同步窗口和 nBL，并按启用场景验证 |
| `nWCKTRAIN` | WCK training 占用时间 | Channel scope 下 WCKTRAIN→ACT1/CAS_RD/CAS_WR 的间隔 | 训练采用行为级固定时延；模型不包含真实训练算法或眼图 | 通常保留基准值或进行校准；结合 WCK 训练开关、DVFS 模式/速率和控制序列设置 |
| `nDVFS` | DVFS 转换完成时间 | Channel scope 下 DVFS→ACT1/CAS/MRW 的间隔 | 改频后的模式恢复或重训练入口；需要与 low/nominal profile 联合校准 | 通常保留基准值或进行校准；结合 WCK 训练开关、DVFS 模式/速率和控制序列设置 |

#### 3.6.8 Refresh、dual-bank refresh 和 RFM

| 参数 | JEDEC 风格含义 | 项目当前实现/作用域 | 校准影响 | 修改建议 / 联动项 |
|---|---|---|---|---|
| `nRFC` | all-bank refresh cycle time | HBM PseudoChannel 或 LPDDR Rank scope 下 REFab→ACT/PRE/REF 的恢复时间；RFMab 为 0 时也可回退使用此项 | 与密度和温度有关；决定 all-bank 维护停顿时间 | 联动核对密度/组织和刷新策略；非 LPDDR6 可补推未显式指定的 RFM 值，刷新间隔不会随之自动同步 |
| `nRFCpb` | HBM/LPDDR5 per-bank、LPDDR6 dual-bank 的恢复时间 | REFdb 对两个目标 Bank 的 ACT1/后续 REFdb 都施加约束；RFMpb 为 0 时回退到此项 | LPDDR6 字段沿用内部名称，不表示存在 REFpb 命令 | 联动核对密度/组织和刷新策略；非 LPDDR6 可补推未显式指定的 RFM 值，刷新间隔不会随之自动同步 |
| `nRFMab` | all-bank RFM 占用或恢复时间 | RFMab 后，在 PseudoChannel/Rank scope 下阻止 ACT/PRE/RFMpb；值为 0 时回退到 `nRFC` | 仅在启用 RFM 时有意义；阈值策略和时序应分开校准 | 非 LPDDR6 通常可省略覆盖，并根据 RFC 补推；LPDDR6 应单独校准，并配套设置 supports_rfm 和策略 |
| `nRFMpb` | per-bank RFM 占用或恢复时间 | Bank scope 下 RFMpb→ACT 的间隔；值为 0 时回退到 `nRFCpb` | 影响高 ACT 压力场景下的维护开销 | 非 LPDDR6 通常可省略覆盖，并根据 RFC 补推；LPDDR6 应单独校准，并配套设置 supports_rfm 和策略 |
| `nRREFD` | refresh 到后续 ACT/refresh 的附加间隔 | HBM 中，PseudoChannel scope 下 REFpb→ACT；LPDDR6 中可作为 REFdb→ACT 的 fallback | 不等同于 `nRFCpb`；前者是共享 scope 间隔，后者是目标 bank 占用时间 | 通常保留基准值；结合刷新命令范围、Bank 配对和激活约束，按本行作用域单独核对 |
| `nREFDB2ACT` | LPDDR6 dual-bank refresh 后到 ACT 的恢复 | PseudoChannel scope REFdb/RFMpb→ACT1；为 0 时依次回退 `nRREFD/nRRDS` | LPDDR6 专用，应从对应 REFdb 表获取 | 一般保留基准；配套刷新命令范围、Bank 配对与激活约束，按本行作用域单独核对 |
| `nREFDB2REFDBS` | 同一刷新行/计数器内不同 Bank 对之间的间隔 | 按 Subchannel/SID/Rank 分别重放计数；本轮尚未覆盖全部 Bank 时，下一次 REFdb 使用 S | JESD209-6 §7.6.1/7.6.2；一轮完成前不得重复访问 Bank | 通常保留基准值；结合刷新命令范围、Bank 配对和激活约束，按本行作用域单独核对 |
| `nREFDB2REFDBL` | 不同刷新行/计数器之间的间隔 | 完成 Bank 数/2 次 REFdb 后，下一次使用 L；REFab 和自刷新退出也会同步计数 | 标准 16 Bank 时每轮 8 次；其他几何结构属于研究推广，不会无条件施加 L | 通常保留基准值；结合刷新命令范围、Bank 配对和激活约束，按本行作用域单独核对 |
| `nREFI` | all-bank refresh 的平均调度周期 | RefreshManager 在 all-bank policy 下生成 refresh 到期点，并根据温度倍率调整 | 表示 refresh 调度周期，不是 refresh 占用时长；减半会提高维护频率 | 联动修改刷新间隔、策略、温度倍率和 Bank 轮转；显式修改其中一项不会自动按比例调整其他项 |
| `nREFIpb` | per-bank/轮转 refresh 的调度周期 | per-bank policy 优先使用此项；值为 0 时回退到 `nREFI` | 与 bank rotation、stack height 和温度模式有关 | 联动修改刷新间隔、策略、温度倍率和 Bank 轮转；显式修改其中一项不会自动按比例调整其他项 |

#### 3.6.9 Mode、低功耗、ECC 和 RAS

REFdb 当前仅支持相同 BA、相邻 BG（0↔1、2↔3）的固定配对，不支持任意 dBG 编码。
显式维护 trace 也应完整轮转，或通过 REFab/自刷新同步；仅靠等待，不能使同一轮中重复访问 Bank 变为合法。
计数在命令实际发出时推进，不会在维护请求入队时推进；在线和离线分别维护各自状态。

| 参数 | JEDEC 风格含义 | 项目当前实现/作用域 | 校准边界 | 修改建议 / 联动项 |
|---|---|---|---|---|
| `nMRW` | Mode Register Write 后的命令恢复时间 | Channel scope 下 MRW→ACT/RD/WR/MRW/MRR 或 LPDDR CAS 命令 | 模式编程序列采用固定时延；该值不表示具体 MR 内容 | 通常保留基准值；结合模式寄存器命令、控制序列和目标工作点设置 |
| `nMRR` | Mode Register Read 后的命令恢复时间 | Channel scope 下 MRR→普通命令/MR 命令 | 当前模型不包含读取返回数据时的 pin 行为 | 通常保留基准值；结合模式寄存器命令、控制序列和目标工作点设置 |
| `nPDEX` | power-down exit 到普通命令可用的时间 | Channel scope 下 PDE/PDX→ACT1/CAS；executor 在 PDX 后设置 row gate | Behavioral PHY 还要求显式发出 PDX；仅修改 Controller 空闲阈值不够 | 通常保留基准值；结合 PDE/PDX、SREFEN/SREFEX 控制序列，并核对控制器低功耗退出延迟 |
| `nSREFEX` | self-refresh exit 到普通访问或维护可用的时间 | Channel scope 下 SREFEN/SREFEX→ACT1/REFdb/RFMpb；通常不小于 `nPDEX` | 与温度和器件有关，影响深度低功耗恢复 | 通常保留基准值；结合 PDE/PDX、SREFEN/SREFEX 控制序列，并核对控制器低功耗退出延迟 |
| `nECCSCRUB` | ECC scrub/repair 行为占用时间 | ECCSCRUB/RASERR 后与 `nRASERR` 取最大值，阻塞 Channel 内 ACT/refresh/RFM/MR | 厂商/RAS policy 相关；当前是行为级固定时间 | 一般保留基准或专项校准；配套相应 ECC/RAS/retry 能力和控制命令，修改数值不自动启用功能 |
| `nRASERR` | RAS error handling/recovery 占用时间 | 与 ECCSCRUB 共同形成 Channel control gate；启用 retry 时还会影响读写恢复 | 表示恢复路径时延，不表示错误发生概率 | 通常保留基准值或专项校准；结合相应 ECC/RAS/retry 能力和控制命令设置；修改数值不会自动启用功能 |
| `nLINKRETRY` | link retry/replay 后到普通数据命令恢复的时间 | HBM 中，RASERR→RD/WR 会使用此项；配置 link protection/retry 时生效 | 与厂商链路和训练有关；当前不模拟实际 flit 重放次数 | 通常保留基准值或专项校准；结合相应 ECC/RAS/retry 能力和控制命令设置；修改数值不会自动启用功能 |

#### 3.6.10 参数之间的组合关系

项目实际检查的不仅是单个字段，还包括以下组合约束：

```text
读完成                  = nCL + nBL
WR → PRE               = nCWL + nBL + nWR
WR → RD                = nCWL + nBL + nWTRS
LPDDR RD → WR          = nCL + nBL + 2 - nCWL
HBM same-SID RD → RD   = max(nBL, nCCDS, same-BG ? nCCDL : 0)
HBM different-SID RD → RD = max(nBL, nCCDR)
ECC/RAS control gate   = max(nECCSCRUB, nRASERR)
LPDDR ACT1 → ACT2     = [nAADMin, nAADMax]
LPDDR ACT1 → RD/WR    = nRCDRD / nRCDWR（绝对 gate）
```

以上主要描述运行时的等待或完成条件，并非配置字段的自动赋值规则。例如，修改 nCWL 会改变
`nCWL+nBL+nWR` 的计算结果，但不会因此自动改写 nWR。配置阶段的补推规则见 3.6.12；
不能把 nRPab 视为必然随 nRP 推导的参数。进行参数敏感性实验时，还需记录发生变化的组合约束。

#### 3.6.11 单位别名和逐项替换方法

当前解析器支持的常用别名包括：`tCK_ps`、`tRCD_RD_ns`、`tRCD_WR_ns`、`tRP_ns`、
`tRPab_ns`、`tRAS_ns`、`tRC_ns`、`tRTP_ns`、`tWTP_ns/tWR_ns`、`tCCDS_ns`、
`tCCDL_ns`、`tRRD_S_ns`、`tRRD_L_ns`、`tFAW_ns`、`tWTR_S_ns`、`tWTR_L_ns`、
`tRTW_ns`、`tRFCab_ns`、`tRFCpb_ns`、`tRFMab_ns`、`tRFMpb_ns`、`tRREFD_ns`、
`tREFI_us`、`tREFIpb_ns/us`、`tREFIdb_ns`、`tREFDB2ACT_ns`、
`tREFDB2REFDB_S_ns`、`tREFDB2REFDB_L_ns`、`tWCKTRAIN_ns` 和 `tDVFS_ns`。

替换为目标器件 Timing 的推荐流程：

1. 先确定 speed-bin、`tCK_ps`、density、stack height 和模式；
2. 复制对应家族的完整 `configs/hbm.cfg` 或 `configs/lpddr.cfg`，在 `[model]`
   选择基准标准，在 `[override]` 逐项记录目标型号的差异，并用 `timing_override_source`
   和 `parameter_reference` 记录来源；
3. 先填 JEDEC 固定项和公式项，再填 vendor-dependent RL/WL/row/refresh/RAS；
4. 同一参数只填写 nCK 或一种时间单位形式，避免后写的字段意外覆盖前面的值；
5. 运行 `--dump-timing-table`，检查数值、来源以及 required/provisional 标记；
6. 对 Controller 使用的每项核心约束，验证 `t-1` 时禁止、`t` 时允许；
7. 运行 same/different BG、读写换向、tFAW、refresh/RFM 和低功耗序列；
8. 最后再用 `--strict-timing-table` 检查器件数值配置是否达到门槛。

<a id="timing-editing"></a>

#### 3.6.12 Timing 修改操作清单

本节说明当前版本如何处理时序参数。通常无需填写整张
Timing 表。复制主模板，选定协议、组织、速率和模式后，只需覆盖本次实验要改动的参数。
HX 等研究用例已显式指定了大量 Timing 参数。如果只修改速率，其余参数不会自动与新速率匹配。

**先分清四件事**

- 基准展开：未指定的 Timing 来自所选协议及其工作点；可能是表值、公式值或研究默认值，
  不保证每个速率/组织组合都有对应器件资料。
- 单位换算：`nCL=36` 固定 CK 数，`tRCD_RD_ns=15` 固定时间；改变 CK 后，前者实际时间改变，
  后者重新换算周期。二者不是相同含义的“锁定”。
- 配置补推：仅对实现明确支持且未显式输入的目标字段进行补推，例如修改 nRAS 或 nRP 后补推 nRC。
- 运行时组合：控制器使用最终参数计算等待时间，例如 `nCWL+nBL+nWR`；这不会自动改写这三个输入。

`[dram.timing] source=research_default` 只声明本段自定义 Timing 的来源，不会启用自动推导，
也不会把所有未填写的基准项统一标记为该来源。若派生值依赖研究值，其来源仍可能标为
research_default，而不是仅凭 source 是否为 derived 判断有没有经过计算。

**按修改目标选择输入**

下表所说的“显式”，包括所选基准段、preset、覆盖段和 CLI 中生效的输入，不限于当前编辑的段。

| 要修改的内容 | 建议填写 | 当前自动处理 | 不会自动替你完成的事 |
|---|---|---|---|
| 速率、组织、SID、模式 | 修改相应主输入，省略无需固定的 Timing | 重新选择或展开未被覆盖的基准 Timing，并换算时间项；根据最终组织计算容量和密度 | 不会生成缺失的厂商 RL/WL；已有显式 nCK 不会自动保持原来的 ns 值 |
| 读写延迟与 burst 占用 | 填写 nCL、nCWL、nBL 中需要研究的项 | 运行时根据最终值组合计算读完成、写恢复和换向时间 | 不会据此自动重填 nWR、nWTRS、nRTW；nBL 也不等同于任意 Host burst 的字节数 |
| 行激活/保持/预充 | nRCDRD、nRCDWR、nRAS、nRP，或对应的时间别名 | 显式修改 nRAS 或 nRP，且未显式指定 nRC 时，补推 nRC=nRAS+nRP | 修改 RCD 不会自动推导 RAS；覆盖 nRP 不会自动同步 nRPab |
| 独立 row-cycle / all-bank PRE | nRC、nRPab 或各自的时间别名 | 保留显式值；当前校验要求 nRC≥nRAS+nRP | 不会把较大的合法 nRC 强行改成等式，也不会推断 nRPab 的器件值 |
| 列间隔、换向、激活窗口 | nCCDS/nCCDL/nCCDR、nWTRS/nWTRL/nRTW、nRRDS/nRRDL/nFAW | 各命令的 scope 和组合约束使用最终值 | 缩短间隔不会自动调整较长间隔；不会根据 nRRD 自动生成 nFAW |
| 刷新恢复 | nRFC/nRFCpb 或 tRFCab_ns/tRFCpb_ns | 非 LPDDR6：显式改 RFC 且对应 RFM 未显式指定时，按项目默认跟随；LPDDR6 RFM 保持独立 | 改 RFC 不会自动重算刷新间隔 REFI；RFC=RFM 不是通用标准定律 |
| 刷新周期、轮转间隔 | nREFI/nREFIpb 或相应的时间别名 | 使用最终输入安排维护操作 | 显式修改 REFI 后不会按比例自动调整 REFIpb；需结合实际刷新策略核对 |
| ACT 两阶段窗口 | nAADMin、nAADMax | split-ACT 模式会检查最早和最晚窗口，并拒绝顺序颠倒的窗口 | 不会把最晚 deadline 当作最小等待时间，也不会据此自动修改 RCD |
| WCK、DVFS、低功耗、MR、RAS 等 | 字典中对应的独立 Timing 项 | 已实现并启用相关命令或模式时，使用这些延迟 | 不会推导真实训练结果，也不保证仅修改数值就能启用相关功能 |

DFI 延迟和 PHY pipeline 属于 3.4 节所述的另一组配置。其默认值和 0 值的含义不适用于普通
Timing。当前不支持 `nRC=auto` 和 `nCL=auto`。若要让未指定的 Timing 使用基准值或触发补推，
应删除或注释掉所有对该项生效的显式输入，而不是填 0。支持 auto 的字段清单见 2.2 节。

**修改位置与冲突处理**

1. 普通模型应在已有 `[dram.timing]` 中修改；集中记录实验差异时，也可写在已有 `[override]` 中。
   不要重复新建同名 section。前一段的 source 不会代替后一段声明来源；后一段应使用
   `timing_override_source=research_default` 说明 Timing 来源。
2. 检查后续覆盖段、所选 preset 和命令行是否再次设置了同一项。相同字段会按优先级覆盖，
   这与“同一 Timing 同时使用 nCK 和 ns 输入”不同。后者会因单位歧义而被拒绝，无法通过调整书写顺序解决。
3. 只要 nRC 等目标字段仍有显式值，就不会触发省略该字段时的补推。尤其不要从 resolved 快照推断
   哪些值会自动变化：快照已写入具体值，适合重放，不适合保留精简的联动输入。
4. 校验失败时，先检查具体输入或约束冲突，不要通过修改 source 标签绕过校验。
   校验通过也不表示所有物理关系都已覆盖，更不表示器件校准已通过。

**两个可操作的修改例子**

例一：复制 HBM 主模板后，在已有 `[dram.timing]` 中设置以下研究值，并确认其他激活段
没有 nRC/tRC_ns 覆盖：

```ini
[dram.timing]
source = research_default
nRAS = 80
nRP = 40
# 省略 nRC：当前实现得到 120 nCK。
# 若另有显式 nRC=125，则保留 125；若为 100，则校验失败。
```

这不是建议真实器件采用 80/40，而是用于说明输入约定。nRPab 不会因此自动变为 40；
实验涉及 all-bank PRE 时应单独检查它。

例二：若要固定 ACT 到 RD 的时间，在同一段中使用以下时间输入，并且不再填写 nRCDRD：

```ini
tRCD_RD_ns = 15
```

以 HBM4 主输入为例，8000 Mb/s 时 CK=500 ps，得到 nRCDRD=30；9000 Mb/s 时
CK≈444.444 ps，因此换算得到 nRCDRD=34。这里仅说明时间换算，不代表 15 ns 适用于这两种器件。

**修改后怎么确认**

假定副本已保存为 `experiments/local/my_model.cfg`，在仓库根目录执行：

```bash
mkdir -p outputs/timing_check
./build-clang-debug/hbm_sim --config experiments/local/my_model.cfg \
  --check-config --dump-resolved-config outputs/timing_check/resolved.cfg
./build-clang-debug/hbm_sim --config experiments/local/my_model.cfg \
  --requests 128 --validate-cmd-trace --validate-dfi-trace \
  --dump-timing-table outputs/timing_check/timing.csv \
  --stats-json outputs/timing_check/result.json
```

第一条命令只检查参数并导出快照；当前 `--check-config` 会提前返回，无法通过附加
`--dump-timing-table` 生成 Timing CSV。第二条命令需进行小规模运行，才会生成该表和检查结果。
查看 resolved 中的最终值及派生说明、timing.csv 中的 nCK、来源和依据，再检查运行完成状态及
命令/DFI 结果。小规模运行通过后，再测试目标场景；这不能替代数据期望值验证或完整的 Timing 边界测试。

<a id="appendix-a-7"></a>

### 3.7 存储、物理、功耗、热和 ECC

| 配置键 | 含义 | 说明 | 修改建议 / 联动项 |
|---|---|---|---|
| `memory_backend` | sparse/mmap_sparse/chunk_file | 可替换后端 | 可选已有后端；配套 capacity、文件路径和 chunk 缓存参数，先验证地址范围 |
| `memory_capacity_bytes` | 后端逻辑容量 | 0 可按 spec 派生；文件后端建议显式 | 通常保持 0，由系统自动采用单实例几何容量；显式设置上限不会改变 DRAM 几何，还需核对输入工作集 |
| `memory_data_file` | payload 文件 | 多 stack 支持 `{stack}` | 可修改路径；持久文件属于配套数据集，多 Stack 应使用独立文件；不要混用不同组织或实验的旧文件 |
| `memory_init_file` | init bitmap 文件 | 可自定义路径 | 可修改路径；持久文件属于配套数据集，多 Stack 应使用独立文件；不要混用不同组织或实验的旧文件 |
| `memory_meta_file` | metadata 文件 | 可自定义路径 | 可修改路径；持久文件属于配套数据集，多 Stack 应使用独立文件；不要混用不同组织或实验的旧文件 |
| `memory_presence_file` | presence bitmap | 可自定义路径 | 可修改路径；持久文件属于配套数据集，多 Stack 应使用独立文件；不要混用不同组织或实验的旧文件 |
| `memory_chunk_size` | chunk_file 块大小 | 性能参数，不改变语义 | 可单独调整宿主缓存；仅 chunk_file 使用，并应结合块大小和缓存条目数估算内存开销 |
| `memory_chunk_cache_entries` | chunk cache 条目数 | 控制宿主 RAM/I/O | 可单独调整宿主缓存；仅 chunk_file 使用，并应结合块大小和缓存条目数估算内存开销 |
| `sparse_density_warning_pct` | 稀疏后端密度告警阈值 | 仅发出告警 | 可单独调整诊断阈值和扫描预算；不改变 DRAM 容量 |
| `topology_stats_scan_limit` | 详细坐标扫描上限 | 0 表示不限制 | 可单独调整诊断阈值和扫描预算；不改变 DRAM 容量 |
| `floorplan` | 物理研究放置开关 | 关闭时 tile_x/y 为 0；不是热模型的总开关 | 可选开关；会影响物理坐标和热图的解读，不能将其视为 thermal_model 开关 |
| `subarrays_per_bank` | 每个 bank 的 subarray 数 | 器件参数 | 通常保留基准值；进行物理布局研究时，应结合 rows/columns、floorplan 和热网格核对；不会据此重算逻辑容量 |
| `mats_per_subarray_x/y` | mat 网格 | 器件参数 | 通常保留基准值；进行物理布局研究时，应结合 rows/columns、floorplan 和热网格核对；不会据此重算逻辑容量 |
| `cells_per_mat_x/y` | cell 网格 | 器件参数 | 通常保留基准值；进行物理布局研究时，应结合 rows/columns、floorplan 和热网格核对；不会据此重算逻辑容量 |
| `microbumps_x/y` | microbump 网格 | 封装参数 | 通常保留基准值；进行物理布局研究时，应结合 rows/columns、floorplan 和热网格核对；不会据此重算逻辑容量 |
| `power_model` | 命令能量模型开关 | 可选 | 可选开关；进行温度实验时，还需检查 thermal_model 是否启用，以及功耗输入是否提供能量 |
| `power_source` | 选择能量计算公式来源 | configured_pj/dramsim3_idd | 可选择已有的能量计算方法；configured_pj 需配套事件成本，dramsim3_idd 需配套电压、IDD 和时序，不会调用外部模拟器 |
| `power_scale` | 所有命令的能量缩放系数 | 敏感性/校准参数 | 可单独进行功耗敏感性实验；该参数也会缩放供给热模型的能量，绝对值需校准 |
| `power_act_pj`、`power_act1_pj`、`power_act2_pj` | ACT/ACT1/ACT2 单次事件成本，pJ | 非负；按协议启用对应事件 | 通常保留基准值或按事件校准；需与 power_source 和实际命令配套，不同作用域的成本不会自动推导 |
| `power_pre_pj`、`power_preab_pj`、`power_cas_pj` | PRE/PREab/CAS 单次事件成本，pJ | 不要将单次事件参数视为累计能量 | 通常保留基准值或按事件校准；需与 power_source 和实际命令配套，不同作用域的成本不会自动推导 |
| `power_read_pj`、`power_write_pj` | 读/写固定事件成本，pJ | 与 per_byte 项共同计入能量 | 联合校准：固定读写事件成本，加上对应 per_byte 成本乘以 payload 字节数，避免重复计入能量 |
| `power_read_per_byte_pj`、`power_write_per_byte_pj` | 读/写每 Byte 成本，pJ/Byte | 按 payload 字节数缩放 | 联合校准：固定读写事件成本，加上对应 per_byte 成本乘以 payload 字节数，避免重复计入能量 |
| `power_refpb_pj`、`power_refdb_pj`、`power_refab_pj` | 各刷新事件成本，pJ | 对应维护命令的作用范围 | 通常保留基准值或按事件校准；需与 power_source 和实际命令配套，不同作用域的成本不会自动推导 |
| `power_rfmpb_pj`、`power_rfmab_pj`、`power_control_pj` | RFM/其他控制事件成本，pJ | 研究输入，需校准 | 通常保留基准值或按事件校准；需与 power_source 和实际命令配套，不同作用域的成本不会自动推导 |
| `power_vdd`、`idd0`、`idd2n`、`idd3n`、`idd4r`、`idd4w`、`idd5ab`、`idd5pb`、`idd6x` | 电压/IDD 输入 | 只有取自目标器件时，数值才具有绝对意义 | 通常不单独修改；需与 dramsim3_idd、电压、各 IDD、器件数量和 Timing 配套，确保来源和组织口径一致 |
| `idd_devices_per_rank` | 每个 rank 的器件数 | 应与组织匹配 | 通常不单独修改；需与 dramsim3_idd、电压、各 IDD、器件数量和 Timing 配套，确保来源和组织口径一致 |
| `idd_burst_cycles` | IDD burst 公式中的持续周期数 | DRAMsim3 辅助验证/校准参数 | 通常不单独修改；需与 dramsim3_idd、电压、各 IDD、器件数量和 Timing 配套，确保来源和组织口径一致 |
| `thermal_model` | 行为级稀疏耦合热模型开关 | 可选；不是完整的 RC 或有限元求解器 | 可选开关；需与 power_model、环境条件、热网格和耦合参数配套 |
| `thermal_ambient_c` | 环境温度 | 边界条件 | 可单独修改环境边界进行实验；还需核对刷新温度策略，不能据此认定器件属于某个温度档 |
| `thermal_rise_c_per_pj` | 能量转化为温升的比例 | 必须校准 | 通常保留或联合校准能量、tick_duration、网格和散热条件；改变每 tick 参数会改变物理时间基准 |
| `thermal_cooling_per_cycle` | 每个 controller tick 的冷却比例 | 必须校准 | 通常保留或联合校准能量、tick_duration、网格和散热条件；改变每 tick 参数会改变物理时间基准 |
| `thermal_grid_cols_per_tile`、`thermal_grid_rows_per_tile` | tile 内热网格 | 仅改变热量离散方式 | 可用于研究热量离散方式；需与 floorplan、物理尺寸及耦合/温升校准配套，不改变逻辑存储容量 |
| `thermal_coupling` | 邻域耦合 | 可选 | 可选热耦合开关；需与横向、纵向和 TSV 参数配套；比较实验时应固定网格 |
| `thermal_lateral_coupling` | 横向耦合系数 | 校准参数 | 通常不单独修改；需结合网格、芯片尺寸、层数、TSV 几何和材料，以及每 tick 的耦合基准，按目标封装校准 |
| `thermal_vertical_coupling` | 纵向耦合系数 | 校准参数 | 通常不单独修改；需结合网格、芯片尺寸、层数、TSV 几何和材料，以及每 tick 的耦合基准，按目标封装校准 |
| `thermal_tsv_coupling_scale` | TSV 纵向缩放系数 | 校准参数 | 通常不单独修改；需结合网格、芯片尺寸、层数、TSV 几何和材料，以及每 tick 的耦合基准，按目标封装校准 |
| `thermal_tsvs_per_grid` | 每个 grid 的 TSV 数 | 封装参数 | 通常不单独修改；需结合网格、芯片尺寸、层数、TSV 几何和材料，以及每 tick 的耦合基准，按目标封装校准 |
| `thermal_chip_dim_x_m`、`thermal_chip_dim_y_m` | 芯片平面尺寸（米） | 热网格几何输入，应来自 floorplan 或封装 | 通常不单独修改；需结合网格、芯片尺寸、层数、TSV 几何和材料，以及每 tick 的耦合基准，按目标封装校准 |
| `thermal_tsv_radius_m` | TSV 半径，米 | 影响研究耦合中的 TSV 面积比 | 通常不单独修改；需结合网格、芯片尺寸、层数、TSV 几何和材料，以及每 tick 的耦合基准，按目标封装校准 |
| `thermal_k_silicon`、`thermal_k_copper` | 材料导热系数，W/(m·K) | 用于简化耦合，并不表示已求解完整的材料热传导 | 通常不单独修改；需结合网格、芯片尺寸、层数、TSV 几何和材料，以及每 tick 的耦合基准，按目标封装校准 |
| `ecc_shadow` | SECDED shadow 开关 | 数据正确性模型 | 可选择启用 payload ECC 行为；需一并检查三个开关。接口 ECC 位数不会自动提供 payload 纠错能力 |
| `ecc_check_on_read` | 读时检查 | 可选 | 可选择启用 payload ECC 行为；需一并检查三个开关。接口 ECC 位数不会自动提供 payload 纠错能力 |
| `ecc_correct_single_bit` | 单比特纠正 | 可选 | 可选择启用 payload ECC 行为；需一并检查三个开关。接口 ECC 位数不会自动提供 payload 纠错能力 |
| `ecc_inject_period` | 周期性注错间隔 | 0 表示关闭 | 可单独设置注错频率；解读结果时，需结合 ECC shadow、读检查/纠错及 fail_on_data_mismatch 设置 |

<a id="appendix-a-8"></a>

### 3.8 输出和验证参数

| 配置键/CLI | 含义 | 修改建议 / 联动项 |
|---|---|---|
| `stats_json` | 机器可读的结果 JSON 路径；summary 也可导出 | 可单独选择输出路径或诊断项；不用于设置器件参数，并需留意输出开销 |
| `dump_resolved_config` | 生效配置快照，包含派生值和来源 | 可单独选择输出路径或诊断项；不用于设置器件参数，并需留意输出开销 |
| `dump_config_diff` | 配置覆盖差异的导出路径；不是终端内置的基准变化清单 | 可单独选择输出路径或诊断项；不用于设置器件参数，并需留意输出开销 |
| `explain_config` | 需要解释覆盖链的配置键 | 可单独选择输出路径或诊断项；不用于设置器件参数，并需留意输出开销 |
| `cmd_trace` | command CSV 路径 | 可单独选择输出路径或诊断项；不用于设置器件参数，并需留意输出开销 |
| `response_trace` | HostResponse CSV 路径 | 可选输出路径；需与 response_delivery_mode 和对应队列配套。CLI 可根据 trace 选项推导响应模式 |
| `transaction_response_trace` | DRAM 子事务响应 CSV 路径 | 可选输出路径；需与 response_delivery_mode 和对应队列配套。CLI 可根据 trace 选项推导响应模式 |
| `dfi_trace` | DFI beat CSV 路径 | 可单独选择输出路径或诊断项；不用于设置器件参数，并需留意输出开销 |
| `dfi_signal_trace` | DFI-like signal CSV 路径 | 可单独选择输出路径或诊断项；不用于设置器件参数，并需留意输出开销 |
| `dump_timing_table` | 最终 timing CSV | 可单独选择输出路径/诊断项；不用于设定器件参数，注意输出成本 |
| `memory_image` | 初始 image | 联动修改：初始镜像地址/内容须匹配当前几何、后端容量和待测数据 |
| `dump_memory_image` | 根据扩展名选择最终镜像格式：`.csv` 为明细表，`.bin` 为可重载二进制 checkpoint，其他扩展名为文本镜像；它与 `memory_data_file` 指定的持久后端文件格式不同 | 可选导出；需结合格式、输出规模和多 Stack 路径设置；导出不会改变容量 |
| `dump_memory_csv` | 最终 CSV image | 可选导出；需结合格式、输出规模和多 Stack 路径设置；导出不会改变容量 |
| `verify_golden` | 仿真后与 golden 比对 | 验证输入须对应相同的工作负载、初始数据和组织，不能随意替换参考文件 |
| `mismatch_report` | 不匹配报告 | 可单独选择输出路径或诊断项；不用于设置器件参数，并需留意输出开销 |
| `dump_thermal_map` | 热 map 输出 | 可选输出路径；配套 thermal_model、网格及多 Stack 文件，坐标解释见输出指南 |
| `validate_cmd_trace` | 运行 command validator | 可单独启用验证；按当前模型检查对应轨迹，不能由 pass 推断完整器件认证 |
| `validate_dfi_trace` | 运行 DFI validator | 可单独启用验证；按当前模型检查对应轨迹，不能由 pass 推断完整器件认证 |
| `fail_on_data_mismatch` | 出现 mismatch 时以状态码 3 退出 | 可选失败策略；通常保留遇错即失败，允许继续运行不代表错误已修复 |
| `--allow-data-mismatch`（仅 CLI） | 出现 mismatch 时仅记录、不报失败；配置文件中应写 `fail_on_data_mismatch=false` | 可选失败策略；通常保留遇错即失败，允许继续运行不代表错误已修复 |

### 3.9 身份与配置检查工具

| 输入 | 含义与边界 | 修改建议 / 联动项 |
|---|---|---|
| `[meta] schema_version` | 配置语法版本；复制主模板时保留 3，它不等同于 DRAM 协议版本 | 通常固定为模板中的 3；修改语法版本不会切换 HBM/LPDDR 协议 |
| `[meta] extends` | 可选的单个父配置路径，相对于当前文件；自包含模板通常无需设置 | 可选结构项；自包含副本通常省略；使用时核对父配置路径和覆盖优先级 |
| `[model] name / base_standard / preset` | 模型名、基础标准和已有 preset；名称不会创建算法或时序 | 可单独修改 name 标签；base_standard/preset 用于选择已有基准，需与组织、模式和显式覆盖配套 |
| `parameter_reference` / `[audit] reference` | 记录本次参数依据的可读信息；Timing 段中的 reference 绑定到该段 | 审计项：根据实际数据来源或研究假设更新，不会自动改变模型数值 |
| `validation_mode` / `[validation] mode` | exploratory/standard/device；自由研究使用 exploratory | 校验策略：研究通常使用 exploratory；standard/device 模式需配套覆盖差异、来源证据和严格门槛 |
| `--check-config`（CLI） | 只解析和构造配置，并检查一致性；不运行负载 | 可按需使用；只检查或解释配置，不能替代仿真回归 |
| `--compare-preset`（CLI） | 输出相对配置基线的覆盖差异；这不同于结果 changes 与内置基准的比较 | 可按需使用；只检查或解释配置，不能替代仿真回归 |

standard 和 device 模式都会拒绝与所选 preset 存在模型参数覆盖差异的配置。在 standard 模式下，必要的 Timing 参数不得标记为 research_default 或 external_reference。
device 模式还要求处理完所有 provisional 项，使用非 generic 的 vendor_profile，并采用来自 vendor 的数值。
程序只检查这些条件，无法验证资料的真实性。有关证据的要求，见审计说明。

查看单项的覆盖链时，可在第 1 节的检查命令中附加 `--explain-config nCL`；对比所选 preset
时则附加 `--compare-preset`。不要把最终 resolved 快照、配置覆盖差异和结果 changes 当作同一种文件。
