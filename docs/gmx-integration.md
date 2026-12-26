# gmx 整合范围

`integrate/gmx-main` 从 gmx `4a29dffa` 创建，合入 main `617d637f` 的目录、工具链和公共运行入口。2026-12-27，main 快进到 `76e81692`，保留原 gmx 历史。之后引入的 [12 月 10 日 RTL 联调](../integration/tests/rtl_delivery/README.md)使用独立的 Flit2HIF 端点。

## 冲突处理

- 使用 main 的 `common/`、`components/`、`axi_StorageStacked/` 和处理器平台布局。旧 `env/`、`gem5_axi/`、`gem5_new/` 不再作为运行入口。
- 保留 mem_sim 自刷新、写延迟统计及相关检查；保留 main 已有的在线 C ABI、临时文件和公共宿主适配。
- 保留 UCIe 新增测试，并使用 main 的结果目录、动态测试计数和汇总检查。
- 保留新增 Bridge 和 hif2mc 源码，按组件与集成层整理；具体构建和验证见各目录说明。
- 原 `gem5_axi/rtl_aou_target.{cc,hh}` 保存在 `integration/src/adapters/ucie_bridge/`。该候选 transactor 尚未加入默认运行源码目标，现有 AXI、Vortex 和 CoralNPU 仍使用 main 的默认后端。

旧环境和平台脚本中的 RTL 选择参数，不能直接替代当前平台入口。后续接入需要显式处理模型构建、后端选择、宿主调度和端到端验证。本轮保留候选源码，未宣称这些接入已经完成。

## 文档与历史

组件的维护说明放在当前文档路径。gmx 中新增的对齐报告和交付手册副本保留在原提交历史中，不恢复为组件根目录的重复说明。例如：

```bash
git show 4a29dffa:mem_sim/20260924对齐.md
git show '4a29dffa:mem_sim/堆叠存储模型交付手册 (副本).md'
```

Bridge 原文档中的旧平台验证记录属于原分支环境，不能作为当前目录和宿主入口已经通过验证的依据。当前分支的实际验证结果须另行记录。

## 本轮验证

2026-11-03 使用仓库私有 GCC 13.4、CMake 3.31.8 和 Verilator 5.048。涉及 SystemC 的独立验证使用仓库 2.3.1/C++17、1fs；mem_sim 和 HIF 使用 C++20。

| 验证入口 | 实际结果 |
|---|---|
| HIF 通用组件独立构建 | 1 项 CTest，通过 9 个协议场景，无内存组件依赖 |
| HIF→mem_sim 集成，含 RTL 示例 | 4/4 项 CTest；真实 Direct、Behavioral、双 stack 后端，读写、mask 和 RMW 数据一致 |
| Bridge 干净 RTL 构建 | lint 及 174 项定向检查通过，未修改 RTL 逻辑 |
| Bridge 后端与 SystemC 单元检查 | 原有三个测试程序通过；真实 RTL→mem_sim 回读 6 项检查通过 |
| Bridge C++/RTL 独立对拍 | 256bit、RP=1 的相同 12 个用例通过，MC 请求、父错误和 AXI 通道计数一致 |
| mock socket 流量源 | C++、RTL 两种模式分别通过 15 项真实数据检查，包括 4KB 突发 |
| 既有公共 AXI 验收 | 19 项原生测试、在线 C ABI、8 个运行场景和负向检查通过 |
| UCIe 验收 | 38/38 项，含 28 个单元断言和 87 个功能断言 |

socket 首次因沙箱禁止 AF_UNIX 通信失败，在允许本地进程通信的环境中重跑通过；首次失败和成功日志均保留。验证产物放在调用方选择的 `results/gmx-integration-20261103/`，不纳入提交。

上述 2026-11-03 结果不包含原生 Vortex/CoralNPU 的 RTL 后端接入；当日也未重跑处理器完整回归、sanitizer 或 Docker 交付。

2026-11-04 的共享存储目录调整、当前入口与验证范围另见 [首版调整记录](../delivery/records/layout-adjustment-20261104.md)。目录归属以 [layout.md](layout.md) 为准。
