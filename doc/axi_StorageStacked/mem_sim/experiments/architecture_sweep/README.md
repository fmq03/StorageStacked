# 定制化 HBM/LPDDR 架构实验

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/mem_sim/`](../../../../../axi_StorageStacked/mem_sim/)。

架构扫描以 HBM 和 LPDDR 两份主配置为输入，通过临时 `[override]` 设置实验参数。各场景都以对应标准的完整组织为基线；不同实验组按各自设计改变参数，具体变化见下文。

- **密度组**（3 点）：各标准按 JEDEC 规格选择密度档位。真实器件改变密度时，`channels`、`banks_per_group` 和 `columns` **保持不变**；`rows` 会随密度改变，HBM4 的 `stack_height` 和对应的 SID 域数量 `sids` 也会改变。
- **refresh 组**（2 点）：只改 `refresh_policy`（`per_bank` / `all_bank`）。
- **组织扰动组**（4 点）：三个单键 ×2 的点（`banks_per_group`、`bank_groups`、
  `columns` 各放大一倍），再加一个 `mixed_shift`，同时调整 `banks_per_group`、`bank_groups`、`rows` 和 `columns`，其中有些值增大、有些减小。**真实器件会按密度档固定这些组织参数**，因此本组是有意偏离 JEDEC 规格的研究扰动，不代表实际器件配置。

基线不是硬编码的，而是每个标准跑一次 `--check-config --dump-resolved-config`
（约 7 ms，不跑仿真）解析出来，存为 `<out>/<standard>/baseline.cfg`。这样设计是为了避免循环论证：容量检查会将 Python 按公式计算的容量与引擎报告的 `aggregate_capacity_bytes` 比较。如果两者都取自同一张硬编码表，检查就无法独立验证容量。

## 密度档位与容量

| 标准 | case | 变化的组织键 | 容量 |
|---|---|---|---|
| HBM3 | `8gb_8h` | rows 8192 | 8 GiB |
| | `16gb_8h` | 基线对照 | 16 GiB |
| | `32gb_8h` | rows 32768 | 32 GiB |
| HBM4 | `32gb_8h` | 基线对照 | 32 GiB |
| | `24gb_12h` | stack_height 12、sids 3、rows 12288 | 36 GiB |
| | `32gb_16h` | stack_height 16、sids 4 | 64 GiB |
| LPDDR5 | `12gb_x16` | rows 49152 | 1.5 GiB |
| | `16gb_x16` | 基线对照 | 2 GiB |
| LPDDR6 | `8gb_sc` | rows 32768 | 2 GiB |
| | `16gb_sc` | 基线对照 | 4 GiB |
| | `24gb_sc` | rows 98304 | 6 GiB |

容量 = `channels × pseudo_channels × sids × ranks × bank_groups × banks_per_group ×
rows × columns × dram_transaction_bytes`，**不含 `stack_height`**。

取值依据：HBM3 的 `SID, BA[3:0]` 恒为 32 banks/PC、`4 banks/BG`，密度只由 rows 区分
（8Gb RA[12:0]、16Gb RA[13:0]、32Gb RA[14:0]）。HBM4 的 `8 banks/BG` 固定，
8Hi/12Hi/16Hi 分别给出 2/3/4 个 SID 域，即 32/48/64 banks/PC；24Gb die 因
RA[13:12]=11 非法，rows 为 3×2¹² = 12288。LPDDR6 每 SC 恒 4 BG × 4 = 16 banks、
page 2 KB，24Gb/SC 的 rows 为 2¹⁶+2¹⁵ = 98304。LPDDR5 恒 16 banks，
12Gb 的 rows 为 2¹⁵+2¹⁴ = 49152。

**未收录 LPDDR5 x8 模式档位。** x8（128Mb × 8DQ）在相同密度下会使接口位宽减半，但引擎的 `achieved_bw_GBps` 只按 payload 除以仿真时间计算，**不随 `data_bus_bits` 改变**（`src/controller/controller.cpp`）。实测将 `data_bus_bits` 设为 8 后，`peak_bandwidth_GBps` 会减半（12.8→6.4 GB/s），而 `achieved_bw_GBps` 仍为 9.526，导致 achieved 大于 peak、利用率超过 100%，与物理情况不符。只有明确建模“接口位宽减半后，相同 payload 的传输时间翻倍”这一关系，才能纳入该档位；因此目前只保留接口位宽相同的 x16 两点。

在 override 中显式设置 `stack_height` 和 `sids`，不依赖引擎根据 `stack_height` 自动推导 `sids`。否则，trace 生成器可能按旧 `sids` 编码地址，而引擎按新 `sids` 解码，造成地址落点与预期不符。

## 组织扰动组

| case | 变化的键 | 容量 |
|---|---|---|
| `bpg_double` | `banks_per_group` ×2 | 基线 ×2 |
| `bg_double` | `bank_groups` ×2 | 基线 ×2 |
| `cols_double` | `columns` ×2 | 基线 ×2 |
| `mixed_shift` | `banks_per_group`/`bank_groups`/`rows`/`columns` 四键，有增有减 | 基线 1.5～2.25 倍 |

前三个 case 分别将一个参数设为基线值的 2 倍，容量也恰好是基线的 2 倍，因此可以直接比较；区别在于**这 2 倍容量增加在哪个组织维度**。例如 HBM4 的 `bpg_double`（2bg × 16bpg = 4096 banks）与
`bg_double`（4bg × 8bpg = 4096 banks）bank 总数相同，但 bank group 的划分不同，
因而走不同的时序作用域（`nRRDL` 按 BG、`nCCDL` 按 BG）。

`mixed_shift` 同时改变四个参数，且调整方向不一，用于观察多个维度同时偏离时模型是否仍保持内部一致。参数先由固定种子 `20260915` 的伪随机序列生成，再**固定写入表中**（见 `run.py` 的 `MIXED_SHIFT`），不会在运行时重新随机生成。这样才能复现实验，并用 `resolved.cfg` 审计实际参数。生成参数时施加三条约束：`bank_groups` 取偶数且 ≥2
（LPDDR REFdb 相邻 BG 配对校验要求）、至少一个键变小且至少一个变大、容量比落在
[0.4, 4] 以免退化成容量实验。

各标准的 `mixed_shift` 取值：

| 标准 | banks_per_group | bank_groups | rows | columns |
|---|---|---|---|---|
| HBM3 | 4→**2** | 4→**12** | 16384→**32768** | 32→**24** |
| HBM4 | 8→**6** | 2→**4** | 16384→**8192** | 32→**64** |
| LPDDR5 | 4→**2** | 4→**12** | 65536→**131072** | 64→**48** |
| LPDDR6 | 4→**2** | 4→**8** | 65536→**196608** | 64→**48** |

LPDDR6 的 bank 总数**保持不变**（2×8 = 4×4 = 16 banks/PC），变化的是行数和列宽。因此该 case 改变了器件几何组织，但没有改变 bank 数。

**本组请求数与基线对照相同**，以保持负载不变，只改变组织参数。若按各自的 bank 数增加请求数，每 lane 的负载也会变化，就无法判断结果差异来自组织还是负载。代价是**bank 数翻倍时覆盖率必然降到约一半**（固定请求数下新增的 bank
到不了）。因此在 HBM3/HBM4 中，三个 case 实际访问的物理 bank 集合与基线相同，带宽结果也会完全一致。这是预期结果。

因此，脚本对本组**只检查容量和单键偏移，不判断带宽趋势**。对于未被访问的 bank，观察到的带宽差异既可能来自并行度，也可能只是负载分布变化。`summary.md` 会并列列出三个 case 与基线的 bank 数、覆盖率和带宽，供人工分析。

## 定向 trace

- **密度组**：请求同时到达并轮转全部 `(lane, bank)`；同一 bank 每轮访问一个从未使用过的
  row，避免 row wrap 产生的 FR-FCFS 命中把"可并行 bank 数"与"调度器重排行命中"
  混在一起。`lane = index % lanes` 与被扫的组织无关，保证各档呈现给机器的 lane/bank
  分解方式一致。
- **refresh 组**：跨 lane 铺开、行数受限以保持页打开、持续到达；两个 case 使用**完全相同**
  的 trace，使 `refresh_policy` 成为唯一变量。

定向地址按 `AddressMapper::Default` 的完整 8 级顺序编码，字段从低位到高位依次为
`column, bank, bank_group, pseudo_channel, sid, rank, channel, row`，byte address 首先
除以 `dram_transaction_bytes`（32 B）得到 line。**不要把 64 B host line 当成列步长**；
每个 host request 仍可在 frontend 中拆成两个 32 B transaction。

## channel_mapper 为什么改成 decoded

`configs/hbm.cfg` 默认 `channel_mapper = xor`，请求进哪个 channel 由
`(line ^ (line>>6) ^ (line>>12)) % channels` 决定，会**覆盖**地址解出的 `channel` 字段。
该哈希是多对一映射，无法通过公式直接反解，因此实验无法精确控制请求落到哪个 channel。在 Python 中复刻该映射，还会使脚本与 C++ 内部实现形成不易察觉的耦合。因此本实验显式写 `channel_mapper = decoded`（LPDDR 本来就是 `decoded`，
不受影响）。这样得到的结果不再代表 HBM 主配置默认的 xor 路由行为。这是为了隔离变量而采用的实验设置，并已按 case 记录在 `resolved.cfg` 和 `result.json` 中。

## 请求数

refresh 组用 `--requests`（默认 512）。密度组的请求数取 `max(--requests, 该档 bank 数)`，使各档**每 lane 负载相同**。lane 数会随密度档变化；若请求数固定不变，密度档越高，每 lane 分到的请求越少，带宽下降可能只是负载变轻，而非并行度降低。可用 `--density-requests`
固定该值（smoke 用它保持快），此时脚本会显式报告"不可比较"而不是给出误导性趋势。

组织扰动组则使用**与基线对照相同的请求数**（即 `max(--requests, 基线 bank 数)`）。本组 lane 数不变；若按各 case 的 bank 数增加请求数，每 lane 负载也会随之变化。两种请求数设置的取舍见上一节。

## 自动门禁

| 检查 | 判定 |
|---|---|
| `completion` | cycles>0、未撞 cycle limit、`data_mismatches=0` |
| `capacity` | Python 按容量公式算出的组织容量 **严格等于** 引擎报告的 `aggregate_capacity_bytes`（全为整数，无浮点容差） |
| `organization drift` | 每个 case 的 `resolved.cfg` 只在它声明的字段上偏离基线——把"单点改动"变成可执行断言 |
| `baseline stability` | 覆盖为空的那个对照 case 逐字段复现解析出的基线 |
| `builtin org fixture` | 模块内 `STANDARD_ORGS`（smoke fixture）与解析出的基线一致 |
| `density basis` | `density_gb` 与容量口径的关系固定下来，防止被当容量读 |
| `address encoding` | 用 `--cmd-trace` 导出的显式 DRAM 坐标校验 Python 侧地址编码与引擎解码一致 |
| `density behavior invariance` | 组织形状相同的密度档（只差 rows）之间，行为指标必须逐位相同 |
| `density scaling` | 只在各档 bank 数不同**且**每 lane 负载相等时比较带宽；否则显式说明无可分辨的并行度轴或不可比较 |
| `refresh scope` | per-bank case 必须有 PB 批且 AB 批为 0，all-bank case 反之 |

`capacity` 和 `organization drift` 检查适用于**全部三个组**的每个 case，包括组织扰动组。每个 case 都必须满足容量公式；组织扰动组的每个 case 都必须只在预先声明的字段上偏离基线。`density behavior invariance`
与 `density scaling` **只作用于密度组**——它们的前提是该组是 JEDEC 密度轴，混入
bank/bank_group/columns 扰动会让结论失真，因此代码里按 `group == "density"` 过滤。

**为何正向检查 `density behavior invariance`。** 按 JEDEC，HBM3 和 LPDDR 在各密度档的 bank 组织与列宽保持不变，因此密度变化只影响容量和地址范围，行为指标理应完全一致。将这一预期写成断言，可以实际检查各密度档的结果是否相同，而不是把没有差异当作未检查项的通过。

**`density scaling` 只在 HBM4 上有效。** 只有 HBM4 的 bank 数随密度档变化
（SID 域 2/3/4 → 2048/3072/4096 banks）；HBM3 恒 1024、LPDDR5 恒 16、LPDDR6 恒 32，
这些标准没有可用于区分并行度的变化维度，脚本会说明无法比较，不会给出趋势结论。输出精度允许 1% 的误差。

`density_gb` 是 Gibit 口径（HBM 按每 die、LPDDR 按每通道子通道），**不是容量**；
容量一律读 `aggregate_capacity_bytes`。任一检查失败脚本返回非零。

## 用法

```bash
# 默认扫描当前两种新标准 HBM4 和 LPDDR6
python3 experiments/architecture_sweep/run.py

# 统一复跑四标准
python3 experiments/architecture_sweep/run.py \
  --standards hbm3,hbm4,lpddr5,lpddr6

# 快速查看 HBM4 工具链
python3 experiments/architecture_sweep/run.py --standards hbm4 \
  --out outputs/experiments/architecture_sweep_quick
```

单 case 默认 120 秒超时，可用 `--case-timeout` 调整。输出包含 `results.csv`、
`checks.csv`、`summary.md`、离线 `trends.html`，以及每个 case 的 `workload.trace`、
`resolved.cfg`、`stats.txt` 与每个标准的 `baseline.cfg`、`probe/cmd_trace.csv`。

刷新组中缩短的 `nREFI/nREFIpb/nRFC/nRFCpb` 均标记为 `research`。其中 `nREFI/nREFIpb` 设为 32，是为了在短时间窗口内观察到维护批次，**不代表物理间隔**；这些设置只用于压力验证，不替代主配置中的 JEDEC/reference timing。

注意，聚合文件（如 `results.csv`）会按本次运行的标准重写，但各标准的 case 子目录**不会清理**。如果先运行四个标准、再只运行一个标准，其他标准的旧目录仍会保留在磁盘上，却不会出现在新的聚合表中，容易让人误以为这些目录对应本次结果。

结果属于模型参数敏感性研究，不代表某款器件。
