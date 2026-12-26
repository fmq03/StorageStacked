# 目录归属与依赖规则

本文件是全仓库目录归属的维护依据。新增功能按既有职责扩展；修改职责边界时须先更新这里，再同步调用方。运行路径见 [运行与调试地图](run-map.md)，环境见 [开发约定](development.md)。

## 顶层所有者

| 位置 | 拥有的内容 |
|---|---|
| `common/` | 项目公共协议契约、工具链、SystemC 提供方选择、通用验证和结果管理机制 |
| `components/<模型>/` | 独立模型实现、组件公开接口、组件专用工具、单组件测试和文档 |
| `integration/` | 共享存储系统的装配、跨模型适配、链路配置、业务检查、两模块和多模块测试 |
| `axi_StorageStacked/` | 独立 JSON/AXI 激励程序、运行脚本、输入样例和应用验收 |
| `vortex_StorageStacked/` | 完整 CPU/GPU 平台、宿主接入、SDK、用户程序和平台验收 |
| `coralnpu_StorageStacked/` | 完整 NPU 平台、宿主接入、SDK/RTL、用户程序和平台验收 |
| `tools/` | 全仓库文档检查、运行证据比较等维护命令 |
| `docs/` | 全仓库架构、维护规则和导航 |
| `delivery/` | 打包、容器交付和交付记录 |

`results/` 和各入口已忽略的构建/结果目录保留生成证据，不属于源码交付目录。个人 `.vscode` 修改单独处理；外置 diagrams 不移回文档树。

## 共享代码怎样归属

目录归属取决于代码理解的对象和维护责任，不取决于调用者数量、文件语言或目录中文件的多少。

- 组件自身的端口接口、算法和内部测试，随组件维护。被集成层引用不会改变所有者。
- 多个模块共同遵守的字段、帧格式和事务类型可以归 `common/interfaces/`，前提是不装配模型、不推进时间、不实现调度。当前 AXI/事务契约保留项目既有位宽和限制，不代表完整 AXI 标准实现。
- 连接两个模型、把一种请求转换成另一模型的请求、推进后端并返回完成，归 `integration/src/adapters/`。
- 通用结果目录机制在 `common/verif/result_core.py`；存储链产物策略在 `integration/config/`；平台专有产物由平台 runtime 扩展。
- `check_memsim.py` 判断存储链业务正确性，归 `integration/checks/`。`summary.py` 提供通用执行与汇总，归 `common/verif/`。
- `check_links.py` 和 `compare_results.py` 面向仓库维护，归根 `tools/`。组件专用工具随组件，不集中搬到根 tools。

独立 AXI 驱动需要的局部辅助留在 AXI 工程；三个运行入口共用的存储业务归 integration；公共契约和工程机制归 common。

## 集成工程内部

```text
integration/
├── include/                 对运行入口或适配器调用方公开的接口
├── src/
│   ├── axi_chain/           标准 AXI 存储链装配和监视
│   └── adapters/            按接口两端命名的跨模型适配
├── python/                  共享参数、路径清单和结果策略适配
├── config/                  共享结果路由、策略与来源记录
├── cmake/                   CMake 目标及清单读取
├── scons/                   gem5 宿主内核下的源码注册
├── checks/                  已有运行证据的数据/协议检查及分析
├── tests/
│   ├── support/             可复用激励、参考端、记分板和 socket 设施
│   ├── checkers/            业务检查器的错误注入测试
│   ├── protocol_link/       AXI2Flit/UCIe 与参考内存
│   ├── rtl_delivery/        交付版两端 RTL、UCIe 和 HIF 控制器或真实内存
│   ├── bridge_memsim/       RTL Bridge 与真实内存
│   ├── hif_memsim/          HIF 与真实内存及小型 SV 主机
│   └── bridge_chain/        C++/RTL 存储链对拍和 socket 场景
└── docs/                    集成接口、连接方式与测试说明
```

`axi_chain` 拥有默认链路的顶层装配。`adapters` 中的名字说明转换两端：`aou_ucie`、`aou_simplemem`、`simplemem_memsim`、`bridge_memsim`、`ucie_bridge`、`hif_memsim`。参考模型和纯造流量设施放在 tests/support，不能混为默认运行后端。

`storage_manifest.json` 是共享源码、include、组件来源、检查器和结果配置路径的唯一来源。CMake、SCons 和 Python 消费同一份清单，只验证所选目标使用的字段；可选模型缺失不能阻断无关入口。

gem5 的 EXTRAS 用 `integration/scons/`，与 Vortex 自己的 `integration/` 保持不同目录名，避免 gem5 按 basename 创建构建目录时冲突。

## 依赖方向

```text
独立 AXI / Vortex / CoralNPU → 共享 integration → components
各层均可使用 common
```

组件不依赖兄弟组件的实现，不依赖 integration 或运行入口。common 不反向导入存储业务，也不从某个运行工程定位公共 SystemC 源码。

平台内部的 `integration/` 由该平台拥有，只负责宿主和共享存储之间的转换。平台私有类型、ELF、SDK、TLM 父事务不能进入共享存储实现。

组件也可保留自己的内部组织。例如 `components/mem_sim/integration/` 提供该模型的在线 C ABI，属于组件对外接口；连接它与另一模型的实现才归根 integration。相同子目录名的所有者由父工程确定。

`tools/` 可由仓库总验收调用；仿真模型不通过它取得业务实现。共用一份源码不要求共用同一种构建工具或 SystemC 二进制。

## 测试与运行入口

| 类型 | 位置和入口 | 验证边界 |
|---|---|---|
| 单组件测试 | 对应组件自身入口 | 独立模型的契约和内部行为 |
| 协议链路 | `integration/run.sh protocol` | 参考内存参与的跨模型传输 |
| 交付 RTL 联调 | `integration/run.sh rtl fl` 或 `rtl memsim` | 双端 RTL 与配套 UCIe，分别接 HIF 行为模型或真实内存 |
| Bridge 联调 | `integration/run.sh bridge <目标>` | 由目标显式选择 RTL、本地内存、完整对拍或 socket |
| HIF 联调 | `integration/run.sh hif test` | HIF 与真实 mem_sim；RTL 主机示例按开关选择 |
| 检查器负向测试 | `integration/run.sh checkers <完整结果>` | 修改证据后检查器必须拒绝 |
| 独立 AXI 应用 | `axi_StorageStacked/run.sh test` | JSON/AXI 输入、真实字节和完整链路 |
| 平台应用 | 各平台自己的 build/user 入口 | 处理器计算、访存与共享存储链 |

`scripts` 编排输入与运行；`cmake/scons` 描述构建；`checks` 判断已有证据；`tests` 构造和覆盖测试场景；`examples` 提供可用输入。无需让每个模型复制所有这些目录，也无需为每种模块组合另建一套工具链与路径注册表。

每个仿真进程使用宿主选定的一套 SystemC 内核，时间基准 1 fs。Vortex 使用 gem5 内核；独立 AXI、CoralNPU 和独立联调选择兼容提供方。公共独立调试前缀由 `common/toolchain/systemc-prefix.sh` 提供。

Bridge RTL 本体、真实内存联调、C++/RTL 对拍和原生处理器 RTL 接入分别报告。当前默认链路仍使用 C++ AouTarget，目录归位不会自动启用原生 RTL 后端，也不会把 Bridge 与 HIF 连接起来。

## 扩展与变更

新模型放 components；新连接放 integration/src/adapters；新跨模型场景放 integration/tests；新平台程序和宿主转换放对应平台；新公共机制放 common；新全仓维护命令放 tools。

移动与逻辑修改分开审阅，保留逐文件映射和恢复路径。验收核对计算、字节、协议和时间反馈；构建成功、退出码和文件存在不能代替这些检查。

各工程 README 说明自己的职责、接口和入口，并引用本规则；不各自维护另一套顶层归属规则。
