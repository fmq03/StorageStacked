# 验证元数据

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/`](../../../../../axi_StorageStacked/)。

验证配置目录保存四种标准的可执行参数集及其来源清单。参数集用于设定比较中的存储组织、Timing、维护、PHY 和流量条件；来源清单记录参数依据，不参与模型解析。

- `hbm3.cfg`：Ramulator2 HBM3 共同面和 DRAMsim3 较老 HBM 辅助面。
- `hbm4.cfg`：项目内 HBM4 单通道路径和 Ramulator2 HBM4 共同面。
- `lpddr5.cfg`：Ramulator2 LPDDR5 共同面。
- `lpddr6.cfg`：Ramulator2 LPDDR6 共同面。
- `project_identity.csv`：项目原创能力及其验证证据绑定。
- `vendor_parameters.csv`：器件级结论仍缺少的厂商参数。

四份 cfg 均通过 `[meta] extends` 继承标准主配置，只保存比较时需要调整的组织、Timing、
维护、PHY 和 workload 条件。配置本身不会运行外部仿真器；`tools/config_selection.py`
负责选择它们，`ramulator2_differential.py` 和 `dramsim3_aux_validation.py` 才会分别
执行外部模型并保存外部版本、入口、原始结果和比较判据。

验证夹具也采用 schema 3，不再沿用旧版本中与几何参数矛盾的显式密度或时钟。
单通道 HBM 夹具中的 density 是根据实际几何和层数折算出的值，不是完整 Ramulator 器件的标称密度。
LPDDR5/6 夹具统一按事务槽计算：参考端原始 `column=1024` 除以地址预取因子 16，
得到 `columns=64`；每个事务槽为 32 B，每行共 2 KiB。当前单 Channel、单 Subchannel 共同面的
容量为 2 GiB，density 为 16 Gibit。LPDDR6 的地址预取因子是 16，不是 BL24，不能除以 24。
旧夹具使用 1024 个事务槽，导致容量扩大 16 倍。现已修正，不再以免责声明代替单位换算。
实际数值与外部型号分别记录在
[profile_index.csv](../../../../../axi_StorageStacked/config/memory/profile_index.csv) 的数值列和 `reference_model` 列。
关闭刷新/RFM 的共同命令比较不使用该配置生成周期性维护命令。
HBM3 参考 preset 显式保存 `nRFC=560 nCK`（参考器件 350 ns / 625 ps），
用于与时序表及显式命令进行外部对照；选择该行时序不再依赖旧的独立 density 输入。
`dramsim3_hbm2_common` 显式保留 1000 ps CK，并按本模型 HBM 的时间公式配置
4000 Mb/s/pin。这是 HBM3 执行语义下对旧协议公共面的抽象，不表示真实 HBM2 接口速率。
该夹具按 DRAMsim3 的 HBM 原始列数乘以 2/BL，换算为 32 个 64 B 事务槽，
每行 2 KiB，单 Channel 容量为 512 MiB；`stack_height=4` 与参考端 `num_dies=4` 对齐。
该 preset 的 timing 中，`nCCDR`、`nRTW`、`nRFCpb`、`nRREFD` 四项在 DRAMsim3 中没有对应字段，属于本项目研究值（`nRFCpb` 数值等于其 `tRFC`），不能作为 DRAMsim3 共同面的证据。

差分脚本会检查参考组织换算、项目实际执行组织和容量，并在 Ramulator 命令场景中覆盖行尾、
下一行、最后一个 Bank 和最后一个事务。参考端仍采用 pass-through 坐标映射。
这些测试无法证明双方的 mapper 对任意字节地址都给出相同结果。本项目的首尾地址写入与读回检查、越界拒绝测试另由
`tests/result_tests.py` 覆盖。配置不会自行启动外部引擎，也不代表已完成器件级校准。

LPDDR6 夹具还将来源分为 timing_reference、timing_derived、timing_jedec 和
timing_project：只有实际对应外部字段的项目才标为 external_reference；nAADMin 和共同面公式标为 derived，
REFdb S/L 标为 JEDEC，未纳入比较的旧项目扩展则保留 research_default。
分段只调整来源声明，不改变这些显式数值；不要将关闭自动刷新/RFM 的差分夹具直接用作器件配置。
