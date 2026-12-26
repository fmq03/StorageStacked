# 运行与调试地图

先按“激励从哪里来、请求经过哪些模块、最终检查什么”选择入口，再看具体目录。下列箭头表示请求方向；读数据、状态和完成响应沿反向路径返回。

## 先选用途

| 你现在想做什么 | 先选哪条路径 |
|---|---|
| 不启动处理器，验证几笔实际内存读写 | 独立 AXI 的 `smoke` 或 JSON `run` |
| 跑 CPU/GPU 用户程序 | Vortex 的 `user/run.sh` |
| 跑 NPU 用户程序 | CoralNPU 的 `user/run.sh` |
| 查 AXI 编解码、credit、UCIe 传输 | 组件自测或简化内存的协议链路测试 |
| 查交付版 AXI2Flit、Flit2HIF 和真实内存 | [单端自测](../components/axi2flit/rtl/README.md)或 [`bash integration/run.sh rtl memsim`](../integration/tests/rtl_delivery/README.md) |
| 查 Bridge RTL 是否正确 | 从 `rtl-test` 到 `rtl-memsim-test`，再到 `rtl-full-link` |
| 查 HIF 接口与内存连接 | HIF 组件测试或 `integration/run.sh hif test` |

正常运行的三个入口共用一条存储链。Bridge 和 HIF 的新增入口用于独立验证；当前处理器入口尚未改用它们。调试某一段时，可以只运行对应的小测试。

## 1. 正常系统运行：三个激励源，一条公共存储链

```mermaid
flowchart LR
    J["JSON 事务驱动"] --> A["AXI256"]
    V["gem5 CPU / Vortex 用户程序"] --> T["TLM / AXI 适配"]
    T --> A
    N["CoralNPU RTL 执行用户程序"] --> C["原生请求 / AXI 适配"]
    C --> A
    A --> F["AXI2Flit"]
    F --> U["AoU 适配与 UCIe 链路"]
    U --> R["AouTarget（C++）"]
    R --> B["公共 MemSimBackend"]
    B --> M["mem_sim：MC / 可选行为 PHY / 存储"]
```

| 运行方式 | 激励从哪里来 | 主要看什么 | 已构建后的入口（仓库根目录） |
|---|---|---|---|
| 独立 AXI | `examples/*.json` 中的事务，由 C++ 驱动产生 AXI 握手 | 返回字节、AXI/Flit 协议和真实内存反馈 | `./axi_StorageStacked/run.sh smoke`；自定义用 `./axi_StorageStacked/run.sh run --input axi_StorageStacked/examples/roundtrip.json` |
| Vortex | `user/<项目>/src/host.cpp`、`kernel.cpp` 编译后的 CPU/GPU 程序产生访存 | 程序计算、实际访存和同一条公共存储链 | `./vortex_StorageStacked/user/run.sh smoke` 或 `llm` |
| CoralNPU | `user/<项目>/src/` 编译后的程序在 NPU RTL 中执行，设备请求经适配产生 AXI | NPU 执行、计算结果和同一条公共存储链 | `./coralnpu_StorageStacked/user/run.sh smoke` 或 `llm` |

独立 AXI 的 `smoke` 是预设小输入；JSON `run` 可自己写事务。它们共用相同存储实现。Vortex 和 CoralNPU 把“文件里的事务”换成“程序执行产生的访存”，并各自拥有独立进程和内存状态。

此处的 UCIe-to-memory 终结端目前是 C++ `AouTarget`。`components/bridge` 中的 RTL Bridge 和 HIF 适配器尚未出现在这条默认路径中。

源码接线入口：[公共链路装配](../integration/src/axi_chain/aou_backend.cc)、[Vortex 接入](../vortex_StorageStacked/integration/storage.cc)、[CoralNPU 接入](../coralnpu_StorageStacked/integration/storage.cc)。

## 2. 分段调试：把问题缩到一个模块或一个接口

### 两模块联调目前有哪些

两模块联调指关注两个功能模块之间的接口。testbench 提供上游激励和末端检查；接口适配及参考应答属于测试装置。当前并非每对相邻模块都有单独的最小测试入口。

| 两个关注模块 | 激励与检查方式 | 当前入口和范围 |
|---|---|---|
| AXI2Flit + UCIe | C++ 产生 AXI，经二者传输；参考端返回应答，检查字节、顺序、credit 与反压 | `link-test full-link` 已有；还带 `AouTarget + SimpleBurstMemory` 参考末端，是带参考对端的协议联调 |
| UCIe + RTL Bridge | 应关注 FDI 接口的消息、credit、反压和响应交付 | 尚无独立的最小业务测试；目前由 `integration/bridge` 的 `rtl-full-link` 覆盖，前后还带 AXI2Flit 和真实 mem_sim |
| RTL Bridge + mem_sim | C++ 直接给 RTL 的 FDI 端发送写/读，检查请求真正到达内存并读回相同字节 | `bash integration/run.sh bridge rtl-memsim-test` 已有，不启动 AXI2Flit 或 UCIe 链路 |
| HIF Adapter + mem_sim | C++ HIF 主机检查读写、掩码和 RMW；开启小型 SV 示例后还可检查信号读写回环 | `bash integration/run.sh hif test` 包含这类检查；其中 `hif2mc_memsim` 是真实后端专用测试 |

Bridge 与 HIF 目前没有接通：Bridge 使用 MC 请求/响应端口，HIF 适配器使用 HIF 命令/数据端口。当前存在的两条内存连接分别是 Bridge→mem_sim 和 HIF→mem_sim。

### 各分段检查的实际范围

| 调试对象 | 激励从哪里来 | 实际涉及的模块和边界 |
|---|---|---|
| mem_sim 本体 | CLI 合成流量、trace 文件，或 C++ 单元测试 | `MemorySystem → MC → 可选行为 PHY → Mem Stack`；不需要 AXI/UCIe |
| AXI2Flit 本体 | C++ testbench 产生 AXI 和对端 AoU 响应/credit | `AXI ↔ AXI2Flit ↔ 测试对端`；不例化真实 mem_sim 或完整 UCIe 链路 |
| UCIe 本体 | 内置 FDI 流量源或 payload 文件 | UCIe 适配、链路/PHY 行为、测试响应端；不执行真实存储访问 |
| AoU/FDI 适配边界 | 手工生成 AoU Flit、FDI FIFO 数据和链路状态 | `UcieAouAdapter` 的握手/反压，加帧格式与 CRC 函数检查；该小测试没有例化完整 `UcieLink` |
| AXI2Flit + UCIe 协议链路 | C++ testbench 产生 AXI 事务 | `AXI → AXI2Flit → UCIe → AouTarget → SimpleBurstMemory`；末端是简化测试内存 |
| Bridge 后端接口 | C++ 直接生成 `MemTxn` 或 `SimpleMemRequest` | 直接检查 Bridge 的内存包装，或 `SimpleMem FIFO → MemSimBackend → MemBackend → mem_sim` |
| Bridge RTL 本体 | C++ Verilator testbench 驱动 FDI、credit、MC 响应等信号 | RTL 顶层及子模块；MC 对端由 testbench 提供，不加载 mem_sim |
| Bridge RTL + mem_sim | C++ testbench 直接生成 AoU/FDI 信号 | `RTL Bridge → MC 请求/响应转接 → MemBackend → mem_sim`；没有前面的 AXI2Flit 和 UCIe 链路 |
| HIF 本体 | C++ HIF 主机和独立 `TimedMemory` 后端 | `HIF Adapter ↔ 测试后端`；用于接口时序、credit、RMW 等检查 |
| HIF + mem_sim | C++ HIF 主机，或 `HifDemoMaster.sv` 信号主机 | `HIF Adapter → HIF 专用 MemSimBackend → mem_sim`；没有 AXI2Flit、UCIe 或现有 Bridge |

`SimpleBurstMemory` 和 `TimedMemory` 为隔离协议问题提供可控对端。它们的测试结果分别报告，不能代替真实 mem_sim 接入验收。

### 常用命令

SystemC 类组件测试先选好内核。固定环境示例：

```bash
source common/toolchain/env.sh
export SYSTEMC_HOME=$(bash common/toolchain/systemc-prefix.sh)
export SYSTEMC_CXX_STANDARD=17
```

该示例使用公共默认 C++17 SystemC；外部安装须选匹配标准，详见[环境说明](../common/toolchain/README.md)。之后按需运行一项：

```bash
# AXI2Flit 单组件；UCIe 单组件
make -C components/axi2flit CXX="$CXX" preflight
make -C components/ucie-model CXX="$CXX" validate

# AoU/FDI 适配边界；协议链路（使用 SimpleBurstMemory）
bash integration/run.sh protocol adapter
bash integration/run.sh protocol full-link
```

以下入口自行加载工具链；纯 RTL、纯内存和 HIF 检查无需前面的 SystemC 准备步骤。需要 SystemC 的 Bridge 联仿目标会通过公共入口选择内核。

```bash
# Bridge RTL 本体；RTL 与真实内存的直接连接
bash integration/run.sh bridge rtl-test
bash integration/run.sh bridge rtl-memsim-test

# Bridge 内存包装的单元检查
bash integration/run.sh bridge test

# HIF 与真实内存；可选 SV 信号激励
bash integration/run.sh hif test
HIF2MC_VERILATOR_DEMO=ON bash integration/run.sh hif test
```

mem_sim 的独立 CLI、trace 和 CTest 用法见[项目指南](../components/mem_sim/docs/项目指南.md)；无需 SystemC。HIF 的无 mem_sim 组件测试见[组件入口](../components/hif2mc/README.md)。

## 3. Bridge 联调中的代码归属

`components/bridge` 保存 RTL 本体和纯 RTL 定向测试。共享适配属于 `integration/src/adapters/`；测试参考和 socket 激励属于 `integration/tests/support/bridge/`；场景与构建编排属于 `integration/tests/bridge_chain/`。这三类代码各有固定位置。
### 为什么这里有不少代码

| 代码角色 | 做什么 | 对应位置 |
|---|---|---|
| 激励和检查 | 生成 AXI/FDI 事务、制造反压、维护独立参考数据、核对响应 | `integration/tests/bridge_chain/tb/`、`integration/tests/bridge_memsim/` |
| C++ 参考路径的内存适配 | 把 `SimpleMemRequest` 突发拆成内存事务，并处理 mask、错误和响应装配 | `integration/tests/support/bridge/mem_sim_backend.*` |
| 内存模型包装 | 使用 C++20 调用真实 mem_sim，向 C++17 宿主提供不含 mem_sim 头的接口 | `integration/src/adapters/bridge_memsim/` |
| 独立 RTL 联仿接线 | 驱动 Verilated RTL、采样 MC 握手、提交内存请求、回送响应并推进时间 | `integration/src/adapters/ucie_bridge/rtl_bridge_systemc.*` |
| socket 流量源与转接 | mock server 造请求，客户端/agent 将请求变成 AXI | `integration/tests/support/bridge/` |
| 构建和运行 | 选择环境、模块路径、C++/RTL 路径与测试 | `integration/tests/bridge_chain/` 的构建/场景脚本 |
| 待接入主链路的候选 | 未来将 RTL MC 接口接回公共 SimpleMem FIFO | `integration/src/adapters/ucie_bridge/rtl_aou_target.*`，尚未加入默认运行源码 |

其中的“接线”包含接口语义转换：突发拆分、字节位置/mask、反压、请求标记、响应配对和时间推进，因此会有实际处理代码。内存调度仍由 mem_sim 完成。

### 同一套 AXI 激励，两条被比较的路径

```text
C++ 参考：
C++ AXI testbench → AXI2Flit → UCIe → AouTarget
    → SimpleMem FIFO → 测试支持 MemSimBackend → MemBackend → mem_sim

RTL 联仿：
同一个 AXI testbench → AXI2Flit → UCIe → RtlBridgeSystemC 包装的 RTL Bridge
    → MC 握手转接 → MemBackend → mem_sim
```

独立 RTL 联仿的 `RtlBridgeSystemC` 内部直接持有 `MemBackend`；这里没有额外串接 C++ `AouTarget` 和 FIFO 型 `MemSimBackend`。`integration/src/adapters/ucie_bridge/RtlAouTarget` 是另一份待接回公共链路的候选，当前未启用。

| 入口 | 激励和用途 |
|---|---|
| `run.sh full-link AXI_DATA_WIDTH_CFG=256` | C++ AXI testbench，检查参考路径及真实内存 |
| `run.sh rtl-full-link` | 相同 AXI testbench，检查 RTL 路径及真实内存 |
| `run.sh rtl-diff` | 比较上述 C++/RTL 的相同用例和事务摘要 |
| `run.sh mock-chain` | mock server 通过 Unix socket 提供请求，agent 转成 AXI，再走 C++ 参考路径 |
| `RTL_BRIDGE=1 run.sh mock-chain` | 相同 socket 激励，改走独立 RTL 联仿路径 |

本表 `run.sh` 的完整路径为 `bash integration/run.sh bridge`。mock server 只是本地测试激励源，其名字里的 gem5 不表示正在运行真实 CPU。外部真实 gem5 socket 示例要求显式 `GEM5_DIR` 和特定外部配置，当前不作为 Vortex 原生入口。

## 4. HIF 是另一条独立验证路径

```text
C++ HIF 主机 / HifDemoMaster.sv
    → 通用 HIF Adapter → HIF 专用 MemSimBackend → mem_sim
```

`HifDemoMaster.sv` 是小型信号激励源。当前 RTL Bridge 输出 `mc_req/mc_rsp`，HIF 适配器接收 HIF 命令、pointer、credit 和数据拍，两者尚未连接。不能把 HIF 示例中的 RTL 激励源理解为现有 Bridge。

HIF 路径用于验证该接口合同以及内存连接；后续接入 Bridge 需要另外确定端口包装和调度。

## 5. 几个同名项怎样区分

| 名字 | 所在位置 | 实际含义 |
|---|---|---|
| `full-link` | `integration/tests/protocol_link` | 协议链路，末端是 `SimpleBurstMemory` |
| `full-link` | `integration/tests/bridge_chain` | C++ 参考联仿，末端是真实 mem_sim |
| `rtl-full-link` | `integration/tests/bridge_chain` | 独立 RTL Bridge 联仿，末端是真实 mem_sim |
| `MemSimBackend` | `integration/src/adapters/simplemem_memsim/` | 当前公共链路使用的 SimpleMem FIFO→在线 C ABI 适配 |
| `MemSimBackend` | `integration/tests/support/bridge/mem_sim_backend.*` | Bridge C++ 参考联仿使用的 SimpleMem FIFO→C++ 内存包装适配 |
| `hif2mc::MemSimBackend` | `integration/src/adapters/hif_memsim/` | 通用 HIF 后端接口→mem_sim 的适配 |

这些适配由各入口分别选择，服务不同接口和可执行程序。它们共享 mem_sim 模型源码；每次运行拥有自己的内存实例。

## 6. setup、build、test 和 Docker 怎样看

- `setup` 准备或检查环境，`build` 编译；两者本身不构成新的激励链路。
- `smoke` 运行预设小用例，`run` 运行一个配置/输入，`test` 批量运行该入口的检查。
- `./accept.sh` 调度既有组件、协议链路、独立 AXI、Vortex、CoralNPU 验收；目前没有自动包含新增 Bridge/HIF 独立入口。
- Docker 是现有入口的交付环境；镜像具有固定源码版本，不能据旧镜像通过推断当前新增模块通过。

本页用于解释当前源码路径，不新增运行模式。具体构建前提、输入和验证记录见[开发文档](development.md)、[AXI 输入说明](../axi_StorageStacked/docs/INPUTS.md)、[Bridge 联仿](../integration/tests/bridge_chain/README.md)、[HIF 集成](../integration/tests/hif_memsim/README.md)及[gmx 整合记录](gmx-integration.md)。
