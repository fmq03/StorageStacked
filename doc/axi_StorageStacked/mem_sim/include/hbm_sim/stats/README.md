# 统计接口

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/mem_sim/`](../../../../../../axi_StorageStacked/mem_sim/)。

- `stats.hpp`：仿真模块共享的原始计数、累计量及必要派生辅助函数。
- `result.hpp`：`ResultValue`、`ResultFields`、`ResultReport` 及序列化/格式化接口。

`Stats` 保存内部测量状态，`ResultReport` 生成对外报告。新增计数时，应先明确其分析用途，再决定是否公开。解释指标时要注明单位和统计范围，尤其要区分主机请求与内存事务、系统时间与控制器累计时间，以及有效数据带宽与接口记账带宽。

summary 使用英文精简人读报告；机器接口使用分区 JSON schema 2，键名不随终端标签变化。
无完成读时延迟为 null；未启用的功耗/热结果不生成。不要用数值零冒充未收集数据。
整数不能先转 double；JSON 不沿用终端舍入精度。

实现见 [src/stats](../../../src/stats/README.md)，
契约见 [输出指南](../../../文档/输出指南.md)。
