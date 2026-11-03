# 目录归属与稳定边界方案

状态：2026-11-04 迁移前提案存档。首版已在 `integrate/gmx-main` 实施，实际目录与有效规则见 [layout.md](layout.md)。本文中的旧路径与建议树保留用于追溯决策，不作为当前运行说明。

## 1. 核心决定

把共享存储集成实现从独立 AXI 驱动工程中分离出来，成为仓库级 `integration/` 工程。三个运行工程保持并列：独立 AXI、Vortex、CoralNPU 都使用它。`common/` 只拥有公共协议契约和工程基础机制。

根目录 `tools/` 保留，拥有全仓库维护命令。目录成立的依据是职责；两个工具也足以有清晰、稳定的归属。

本次希望冻结的是顶层所有权、依赖方向、共享库边界和运行入口。后续增加组件、连接方式或测试时，放进预留位置，不重新拆分这几个层。组件内部源码与上游工程仍可正常演进。

## 2. 按所有者判定归属

| 目录 | 拥有什么 | 不应收纳什么 |
|---|---|---|
| `components/<模型>/` | 独立模型实现、模型公开接口、模型专用工具和单组件测试 | 为另一模型定制的后端连接，特定处理器平台的代码 |
| `integration/` | 共享存储链的装配、跨模型适配、存储链验证与分析、两模块和多模块测试 | gem5/CoralNPU 私有类型、用户程序、通用环境安装机制 |
| `axi_StorageStacked/` | JSON/AXI 激励驱动、独立运行流程、该驱动的样例与验收 | Vortex/CoralNPU/HIF 必须到这里读取的共享存储实现和清单 |
| `vortex_StorageStacked/` | CPU/GPU 平台接入、SDK、用户程序、平台参数与计算检查 | 复制一份共享存储链实现 |
| `coralnpu_StorageStacked/` | NPU 平台接入、SDK/RTL、用户程序、平台参数与计算检查 | 复制一份共享存储链实现 |
| `common/` | 公共协议契约、工具链、SystemC 提供方选择、通用验证与结果管理机制 | 拓扑装配、访存请求转换、具体链路产物的业务策略 |
| `tools/` | 全仓库文档检查、运行结果比较等维护命令 | 某个组件或平台专用工具，运行链路必需的协议检查器 |

“被几个调用者使用”不是归属标准。`check_memsim.py` 即使被三个入口使用，仍然理解存储链业务，归 `integration/checks/`；`common/verif/summary.py` 不决定测试哪种硬件，只提供执行与汇总机制，归 `common/`。

协议契约可以进入 `common/interfaces/`，前提是它定义项目共享的类型、字段或交换格式，不装配模型、不推进时间、不实现调度。组件自己的端口接口和算法仍由组件拥有，不能因为被集成层使用就全部搬进 common。

## 3. 建议目标目录

```text
StorageStacked/
├── common/
│   ├── interfaces/                  # 项目公共协议契约
│   ├── toolchain/                   # 基础工具链与环境说明
│   ├── cmake/                       # 通用构建机制、SystemC 提供方选择
│   ├── verif/                       # 通用测试执行和结果管理机制
│   └── third_party/systemc/         # 仓库提供的独立 SystemC 源码
├── components/
│   ├── axi2flit/
│   ├── ucie-model/
│   ├── mem_sim/
│   ├── bridge/
│   └── hif2mc/
├── integration/                     # 共享存储集成工程
│   ├── CMakeLists.txt
│   ├── SConscript                   # gem5 使用宿主内核编译共享源码
│   ├── storage_manifest.json        # 共享目标和路径的唯一来源
│   ├── include/storage_axi/         # 对驱动公开的存储接口
│   ├── src/
│   │   ├── axi_chain/               # 标准 AXI→UCIe→内存装配
│   │   └── adapters/                # 跨模型连接、可选后端
│   ├── python/                      # 共享配置、路径与结果策略适配
│   ├── cmake/                       # 该集成工程的构建支持
│   ├── config/                      # 共享链路参数和结果路由策略
│   ├── checks/                      # 存储链数据/协议验证及分析
│   ├── tests/
│   │   ├── support/                 # 激励、记分板、参考端、socket 测试设施
│   │   ├── checkers/                # 检查器的正常/异常输入回归
│   │   ├── protocol_link/           # AXI2Flit/UCIe，使用参考内存
│   │   ├── bridge_memsim/           # RTL Bridge 与真实内存
│   │   ├── hif_memsim/              # HIF 与真实内存
│   │   └── bridge_chain/            # C++/RTL 完整对拍和 socket 场景
│   └── docs/
├── axi_StorageStacked/              # 独立 AXI 驱动工程
│   ├── CMakeLists.txt
│   ├── run.sh
│   ├── src/                        # 正式独立驱动程序
│   ├── scripts/                    # 输入处理和运行编排
│   ├── examples/                   # JSON 输入样例
│   ├── tests/                      # 驱动输入、输出和端到端验收
│   └── docs/
├── vortex_StorageStacked/           # 保留完整平台工程
├── coralnpu_StorageStacked/         # 保留完整平台工程
├── tools/                          # 仓库维护命令
├── docs/                           # 全仓库架构、规则与导航
├── delivery/                       # 交付包装
└── results/                        # 已忽略的运行证据
```

两个处理器工程内部的 `integration/` 继续表示各自的平台接入，只处理宿主和共享存储之间的转换。它们的所有者由父项目决定，不与仓库级共享集成工程争夺同一段实现。

组件内部既有的 `src/include/tb/tests/tools` 由组件维护，不要求为外观一致重排上游工程。平台 SDK、Vortex 和 CoralNPU 的上游源码也不在本次全仓目录整理中重新布局。

## 4. 依赖方向

```text
独立 AXI / Vortex / CoralNPU
            ↓
     共享 integration
            ↓
       components
            ↓
         common
```

各层可直接使用 common。components 不能依赖 integration 或运行工程，也不能依赖兄弟组件的实现。common 不能反向定位运行工程中的源码或导入业务模块。

仓库总验收可调用 tools；仿真实现、模型库及基本验证机制不通过 tools 获得业务能力。工具执行程序也不会被链接进仿真模型。

SystemC 按宿主选择，每个进程保持一套内核和 1fs 基准。Vortex 保留 gem5 内核；独立驱动/CoralNPU 使用兼容提供方。目录统一不要求把 CMake、SCons、Bazel 或宿主内核统一成一种。

## 5. 现有文件如何归属

| 当前位置 | 建议归属 | 原因/处理方式 |
|---|---|---|
| `axi_StorageStacked/storage_axi/aou_backend.*` | `integration/src/axi_chain/`，公开头放 `include/storage_axi/` | 三个驱动共同使用的顶层装配 |
| `storage_axi/axi_signals.hh`、`storage_config.hh` | `integration/include/storage_axi/` | 共享存储接口与配置契约 |
| `storage_axi/memsim_backend.*`、`axi_monitor.*`、`link/ucie_aou_adapter.h`、`link/aou_target.h` | `integration/src/` 的装配或适配实现 | 运行时处理跨模型连接与协议/内存转换 |
| `storage_axi/link/simple_burst_memory.h` | `integration/tests/support/` | 简化测试内存，只供测试闭环 |
| `storage_axi/link_options.py` | `integration/python/` | 共享存储链参数处理，非独立 AXI 驱动专用 |
| `axi_StorageStacked/checks/` 中检查器和视图 | `integration/checks/`，其中结果策略适配归 `integration/python/` | 三个入口复用的存储链检查和分析 |
| `axi_StorageStacked/checks/*_negative.py` | `integration/tests/checkers/` | 它们验证检查器能否拒绝错误证据，属于检查器的测试 |
| `axi_StorageStacked/storage_manifest.json`、`cmake/storage_manifest.cmake`、`scripts/storage_manifest.py` | `integration/`、`integration/cmake/`、`integration/python/` | 路径归共享工程；驱动不再成为其他驱动的元数据提供方 |
| `axi_StorageStacked/config/result_layout.json` | `integration/config/` | 公共存储链产物策略；驱动专有策略仍留各自项目 |
| `axi_StorageStacked/config/sources.json`、`VERSION` | `integration/` 的版本与来源记录 | 当前主要标识共享存储实现，独立驱动可另记录自己的应用版本 |
| `axi_StorageStacked/examples/axi_storage.cc` | `axi_StorageStacked/src/axi_storage.cc` | 当前实际独立运行程序的主入口 |
| `axi_StorageStacked/scripts/run.py`、`smoke.py` | 保留在独立 AXI 驱动 | 属于 JSON/AXI 输入与运行流程 |
| `axi_StorageStacked/scripts/test.py` | `axi_StorageStacked/tests/`，仍由 `run.sh test` 调用 | 独立驱动自身的验收程序 |
| `axi_StorageStacked/examples/*.json` | 保留原项目 | 可运行输入样例 |
| `axi_StorageStacked/tests/link/` | `integration/tests/protocol_link/` | 跨模型协议回归，非 AXI 驱动应用自身的测试 |
| `integration/hif_memsim` 中真实 Backend | 仓库级 `integration/src/adapters/hif_memsim/` | HIF→mem_sim 可复用适配 |
| `integration/hif_memsim` 中测试及 SV 主机 | 仓库级 `integration/tests/hif_memsim/` | 联合验证的激励与检查 |
| 当前 `integration/bridge` 中可复用 RTL/内存转接 | 仓库级 `integration/src/adapters/` | 由接口职责命名目标，候选目标显式关闭默认接入 |
| 当前 `integration/bridge` 中 C++ 参考后端、BFM、记分板和 socket 激励设施 | 仓库级 `integration/tests/support/` 或具体场景 | 只用于对照/造流量的实现不充当默认运行库 |
| 当前 `integration/bridge` 中各类 testbench | 仓库级 `integration/tests/` 对应场景 | 可共用激励和参考设施，不为每个场景另复制一套工程 |
| `axi_StorageStacked/third_party/systemc` | `common/third_party/systemc/` | 公共提供方不再反向引用一个驱动的源码目录；保持上游原样 |
| `common/verif/result_core.py` 中业务文件名、trace 层名和路由策略 | 分别由共享集成/驱动配置提供 | common 保留机制；不在通用机制中写死 NPU、mem_sim 等产物策略 |
| `tools/check_links.py`、`tools/compare_results.py` | 保留根目录 tools | 面向全仓库维护，不属于某个运行入口 |

`components/axi2flit/systemc/include` 中的 `axi_if.h`、`axi_contract.h`、`simple_mem_if.h` 定义本项目共用的 AXI/事务契约，建议本次一起提取到 `common/interfaces/`。它们的现有位宽限制和字段语义必须原样保留，不能顺便声称扩展为完整标准实现。编码器、解码器、credit 管理和模型算法仍留组件。

这份表表达所有权，不能直接按整目录批量剪切：Bridge 的参考实现与可复用适配要先区分；文档也按内容分别归共享接口、独立驱动或平台。迁移时保留原始历史与逐文件映射。

## 6. 构建、检查与测试怎样统一

- integration 提供共享构建目标和唯一 manifest。CMake 与 gem5/SCons 读取同一份目标元数据，只验证选中目标实际使用的依赖，候选模型缺失不能阻塞无关目标。
- 三个运行工程消费共享接口和构建目标，不再从独立 AXI 驱动读取源码、检查器或结果路由。
- `StorageStacked::axi` 等现有库接口可以保留；Vortex 仍针对 gem5 内核编译同一份源码，不直接混用 Accellera 二进制。
- `scripts` 编排输入与运行，`checks` 判断实际业务证据，`tests` 生成测试激励并覆盖场景，`cmake` 描述构建。各目录不通过“文件恰好是 Python/C++”决定归属。
- 组件测试由组件拥有；跨组件测试由 integration 拥有；前端应用/计算验收由各运行工程拥有。独立子测试不必各自再创建一套工具链、路径注册表和运行栈。
- 共享测试支持可复用 BFM、记分板和参考端；组件专用测试辅助仍由组件维护并显式提供给集成测试使用，组件测试不得反向依赖 integration。
- 各入口可以继续使用适合自己的构建工具；统一 `build/run/test` 的含义、用例范围和结果证据。`test` 成功不能被解释为未选择的 RTL/平台组合也已验证。
- 纯单组件、参考内存协议测试、真实 mem_sim、RTL 替代、原生处理器接入分别记录覆盖范围，不互相替代。
- 恢复本次 HIF 拆分改变的 sanitizer 覆盖；真实后端插桩范围与原有开关含义一致，并实际验证。

现有结果目录、平台缓存位置和用户项目结构尽量保持。公共结果机制与共享路由、平台路由分开，并以现有 `Layout.merged` 一类机制组合，不因为源码移动再改变一遍原始结果格式。

## 7. 规则如何长期执行

新增文件先回答“这个文件理解什么、由谁维护”：

1. 新独立模型及其内部自测：`components/<模型>/`。
2. 新模型连接或后端适配：`integration/src/adapters/`。
3. 新跨模型测试：`integration/tests/<场景>/`；仅在需要时增加测试子目录，不增加并行运行栈。
4. 新 CPU/GPU/NPU 程序、设备参数或宿主转换：对应运行工程。
5. 不认识具体业务链的环境、构建、验证机制：`common/`。
6. 全仓库维护命令：根目录 `tools/`；组件专用工具随组件，不汇入根 tools。

组件/平台专用实现不会因为有第二个调用者就自动晋升为 common。重复代码先检查语义与公共接口，再决定共享；不能仅按函数名或类名合并。

方案实施后，正式规则收敛到 `docs/layout.md`，根 AGENTS.md 引用它。各工程 README 只说明本工程职责、公开入口和对共享工程的依赖，不各自维护相互冲突的全仓目录树。本文作为迁移提案保留或归档，不成为第二份有效规则。

冻结后的扩展是在既定职责下新增组件、适配或测试；不再把共享代码在 AXI、common 和其他目录之间来回迁移。真正改变职责边界时，才重新做显式架构决定。

## 8. 实施与验收边界

本提案不接入新的原生 RTL 后端，也不连接当前尚未连接的 Bridge 与 HIF。原生接入是后续功能任务，代码位置在本次按所有权确定。

建议在现有整合分支中分阶段形成可审阅提交：

1. 保存当前工作和基线，记录逐文件归属；保留恢复路径与现有 stash。
2. 只做内容与权限不变的移动，单独提交。
3. 调整 include、manifest、CMake/SCons、Python 路径和入口；单独提交。修正可选依赖和 sanitizer 问题。
4. 分离通用机制和业务策略，先保持外部行为，再考虑在固定目录内消除重复代码；不在文件移动提交中改模型算法。
5. 验证后更新正式维护约定和文档导航，冻结职责与对外入口。

验收必须覆盖依赖选择、单组件、协议链路、HIF、Bridge RTL/真实内存/对拍、三个原有运行入口，以及原始数据与协议记录。Vortex 比对固定 guest 程序、库、参数和路径，不以额外时间容差掩盖迁移差异。每进程一套宿主内核、1fs 基准不变。

移动后检查空目录、旧路径残留、文档链接、公开目标和调用方向；纯移动核对内容与可执行位。测试应证明真实字节、协议和计算结果，不只证明能找到文件或进程退出成功。

`.vscode` 的个人改动单独保留，不纳入这轮提交；既有外置 diagrams 不移回仓库。不合入 main，不推送远程，直到用户另行授权。
