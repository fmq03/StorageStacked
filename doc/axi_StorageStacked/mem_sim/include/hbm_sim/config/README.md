# 配置库接口

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/mem_sim/`](../../../../../../axi_StorageStacked/mem_sim/)。

- `document.hpp`：读取文档、继承、选择与分层，保留来源路径/行号。
- `model.hpp`：模型 key 白名单、所有版本共用的联动推导、原子覆盖与 `build_model()`。
- `parse.hpp`：CLI 和库共用的严格数值、布尔解析。
- `fields.hpp`：普通字段的 typed setter/getter、Timing 别名和单位转换；
  用于解析、来源定位、最终配置导出和结果取值，不负责平台运行或参数联动。

config 模块负责生成 `DramSpec`，供后续模型构建使用。流量源、`MemorySystem`、控制器选项和存储模型选项由调用方创建；请求执行、队列及数据状态则由对应运行模块管理。