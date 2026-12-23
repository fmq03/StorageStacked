# 配置目录

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/`](../../../../axi_StorageStacked/)。

创建模型配置时，请先复制 HBM 或 LPDDR 的自包含主模板，再修改要研究的参数。HBM 模板默认设置 `sids=auto`，层数变化时会先联动 SID，再据此计算容量和密度。
如果需要固定逻辑组织，可显式填写正整数 SID。组织参数的联动规则和器件 Timing 的来源应分别核对，详见[配置指南](../../mem_sim/文档/cfg指南.md)。

| 文件 | 用途 |
|---|---|
| [hbm.cfg](../../../../axi_StorageStacked/config/memory/hbm.cfg) | HBM3/HBM4 家族主模板 |
| [lpddr.cfg](../../../../axi_StorageStacked/config/memory/lpddr.cfg) | LPDDR5/LPDDR6 家族主模板 |
| [profile_index.csv](../../../../axi_StorageStacked/config/memory/profile_index.csv) | 参数集位置和来源索引，不是运行配置 |
| [validation/](validation/README.md) | 列出双方共同支持的命令所需的对齐条件和审计元数据，不能用作完整的器件模板 |
| [examples/configs](../../../../axi_StorageStacked/mem_sim/examples/configs) | 单实例和多实例自包含 Demo |
| [experiments/local](../../../../axi_StorageStacked/mem_sim/experiments/local) | 自定义研究用例 |

字段说明、分节用法、主输入及派生关系统一见[cfg指南](../../mem_sim/文档/cfg指南.md)；
启动命令见[项目指南](../../mem_sim/文档/项目指南.md#usage)，机器结果见[输出指南](../../mem_sim/文档/输出指南.md#json)。

主模板中省略的完整协议和 Timing 基准由 src/dram/profiles.cpp 展开。
每次实验都应使用 `--dump-resolved-config` 保存解析后的配置，以核对实际生效值。来源信息及外部参考的声明要求见
[审计](../../mem_sim/文档/审计.md)。这里不另维护一套字段表或默认数值表。

`profile_index.csv` 中的 `speed_bin_mbps`、`density_gb`、`stack_height` 记录该行
`config + standard + preset` 解析出的实际模型值，回归测试会将其与 resolved 配置逐项比较。
`reference_model` 单独记录外部参考型号；型号名称中的密度、层数和速率不代表实际执行参数。
单通道共同面不代表完整参考器件，具体比较范围见该行 `claim_boundary`。
