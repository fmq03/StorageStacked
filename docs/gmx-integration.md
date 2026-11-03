# gmx 整合范围

本分支从 gmx `4a29dffa` 创建，合入 main `617d637f` 的目录、工具链和公共运行入口。原 gmx 提交保留在分支历史中；本分支尚未合回 main。

## 冲突处理

- 使用 main 的 `common/`、`components/`、`axi_StorageStacked/` 和处理器平台布局。旧 `env/`、`gem5_axi/`、`gem5_new/` 不再作为运行入口。
- 保留 mem_sim 自刷新、写延迟统计及相关检查；保留 main 已有的在线 C ABI、临时文件和公共宿主适配。
- 保留 UCIe 新增测试，并使用 main 的结果目录、动态测试计数和汇总检查。
- 保留新增 Bridge 和 hif2mc 源码，按组件与集成层整理；具体构建和验证见各目录说明。
- 原 `gem5_axi/rtl_aou_target.{cc,hh}` 保存在 `axi_StorageStacked/integration/bridge/native/`。该候选 transactor 尚未登记到公共运行 manifest，现有 AXI、Vortex 和 CoralNPU 仍使用 main 的默认后端。

旧环境和平台脚本中的 RTL 选择参数，不能直接替代当前平台入口。后续接入需要显式处理模型构建、后端选择、宿主调度和端到端验证。本轮保留候选源码，未宣称这些接入已经完成。

## 文档与历史

组件的维护说明放在当前文档路径。gmx 中新增的对齐报告和交付手册副本保留在原提交历史中，不恢复为组件根目录的重复说明。例如：

```bash
git show 4a29dffa:mem_sim/20260924对齐.md
git show '4a29dffa:mem_sim/堆叠存储模型交付手册 (副本).md'
```

Bridge 原文档中的旧平台验证记录属于原分支环境，不能作为当前目录和宿主入口已经通过验证的依据。当前分支的实际验证结果须另行记录。
