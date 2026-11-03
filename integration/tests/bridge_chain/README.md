# Bridge：UCIe 链路 ↔ 堆叠存储之间的协议转换与适配层

本目录拥有 Bridge 链路测试的构建与运行场景。可复用适配由 `integration/src/adapters/` 拥有，C++ 参考与 socket 激励由 `integration/tests/support/bridge/` 拥有。RTL 本体位于
[components/bridge](../../../components/bridge/README.md)。当前独立验证路径为：

```text
AXI 驱动 → AXI2Flit → UCIe → C++ AouTarget 或 RTL Bridge → mem_sim
```

main 的公共 AXI、Vortex 和 CoralNPU 运行入口仍使用原后端。候选
`integration/src/adapters/ucie_bridge/rtl_aou_target.{cc,hh}` 尚未加入默认运行源码目标；原生处理器接入留待后续验证。
本目录中的 socket 流量源用于独立验证。

按激励来源和测试范围选择入口，见[运行与调试地图](../../../docs/run-map.md)。此处只维护场景编排与 testbench；共用适配和测试支持通过构建路径引用，不再各复制一套实现。

RTL Bridge 是 **UCIe/AoU 协议域到内存控制器事务域**的终结与转换层。它负责 FDI
PLP 收发、AoU 消息编解码、credit、请求与写数据配对、burst 展开与 32B 边界事务
生成、lane/mask 转换、tag/outstanding/reorder，以及响应重新打包。RTL 下游是固定的
MC `valid/ready` 请求/响应流，不是 AXI，也不包含 DRAM 调度、DFI、PHY 或物理链路
CRC/重放。

当前独立 RTL 联仿由 `RtlBridgeSystemC` 包装 Verilated RTL，并直接使用
`bridge::MemBackend` 将 MC 请求送到真实 mem_sim、推进时间和回送完成响应。
C++ 参考路径则是 `AouTarget → 测试支持 MemSimBackend → MemBackend → mem_sim`。
两条路径使用同一套 AXI testbench 和独立参考数据进行检查。

候选 `integration/src/adapters/ucie_bridge/RtlAouTarget` 把 MC 信号转成公共 `SimpleMemRequest`，准备复用主链路
通过在线 C ABI 连接内存的后端；该候选尚未接入。`Gem5AxiAgent` 和 AF_UNIX socket
路径用于独立验证。

RTL 模块和历史实施说明见 [RTL 说明](../../../components/bridge/rtl/README.md)
与 [实施计划](../../../components/bridge/docs/RTL_IMPLEMENTATION_PLAN.md)。
原分支中的原生 gem5 验证记录不代表当前入口已经完成接入。

当前代码对应的顶层连接、事务引擎展开和端口说明见
[Bridge RTL 内部详细结构图](../../../components/bridge/docs/RTL_STRUCTURE.md)，附 SVG/PNG 和可编辑图源。

## RTL 模块边界

```text
storage_bridge_top
  storage_bridge_rx
    fdi_rx_unpack -> aou_msg_decode
  bridge_transaction_engine
    bridge_req_buffer -> bridge_fifo
    bridge_scheduler -> bridge_read_fsm / bridge_write_fsm
    bridge_outstanding -> bridge_reorder_buffer -> bridge_response_gen
    bridge_assertions
  bridge_credit_mgr
  fdi_tx_packer
```

`bridge_transaction_engine` 是编排层，仍持有 parent 表、每 RP 顺序队列、credit
归还时机和单项 MC issue 寄存器；其余主要数据通路和状态已经拆入独立模块。各模块
寄存器归属、容量和握手时机见 [RTL 内部详细结构图](../../../components/bridge/docs/RTL_STRUCTURE.md)。

## 依赖和环境

源码与 include 路径由 `integration/storage_manifest.json` 提供；直接使用
当前 AXI2Flit、UCIe、公共协议头和集成层。`scripts/vendor.sh` 仅检查依赖，
不复制源码，也不应用已过时的 AoU 补丁。

需要 C++20 编译器构建 mem_sim；SystemC 使用方按调用方指定的标准构建。
`SYSTEMC_HOME` 与 `SYSTEMC_CXX_STANDARD` 必须对应同一套兼容库，支持 lib 和 lib64。
RTL 目标另需 Verilator。固定工具链入口如下，也可自行准备环境后直接调用 Make：

```bash
bash integration/run.sh bridge test
bash integration/run.sh bridge rtl-test
bash integration/run.sh bridge rtl-memsim-test
bash integration/run.sh bridge full-link-all
bash integration/run.sh bridge rtl-full-link
bash integration/run.sh bridge rtl-diff
bash integration/run.sh bridge mock-chain
RTL_BRIDGE=1 bash integration/run.sh bridge mock-chain
```

入口加载仓库私有工具链。涉及 SystemC 的目标复用公共选择入口；
纯 RTL、纯 mem_sim 目标无需安装 SystemC。可以设置 `SS_TOOLCHAIN_PREFIX` 复用工具链，
或设置 `SYSTEMC_HOME`、`SYSTEMC_CXX_STANDARD` 选择兼容内核。

`run_gem5_chain.sh` 是原分支的外部 socket 示例，必须显式提供 `GEM5_DIR`，且该工程
需有 `projects/memory/gem5/soc_axi.py`。它不会自动接入本仓库的原生 Vortex 入口。

`make help` 列出全部目标。构建参数可在命令行覆盖：

| 变量 | 默认 | 说明 |
|---|---|---|
| `AXI_DATA_WIDTH_CFG` | `512` | C++ 参考/全链路 testbench 的最大 AXI 位宽；RTL 当前固定 256bit |
| `SYSTEMC_HOME` | 入口选择；直接 Make 为 `/usr` | 调用方提供兼容 SystemC |
| `MEM_SIM_DIR` | manifest 的 `memsim_source` | mem_sim 源码位置 |
| `FULL_LINK_ARGS` | 空 | 传给全链路 tb 的运行参数，如 `--rp 2 --stress` |

## 原 gmx 环境中的历史验证记录

以下结果保留自原分支，当前分支实际执行结果应单独记录；尤其原生 gem5/处理器接入尚未在当前入口验证。

| 阶段 | 内容 | 结果 |
|---|---|---|
| **P0a** | vendored 依赖自检（Config 契约 + 链路训练到 Active） | 10/10 |
| **P0b** | 纯 C++ 后端自证：参考字节数组对拍、定向 `decoded` 塌缩探测 | 14/14，2000 次随机读写 0 处不一致 |
| **P1** | Bridge 单元测：lane 旋转、三类预校验错误、byte_mask 语义、多拍突发 | 23/23 |
| **P2** | 全链路替换：上游 `tb_full_link` 的 12 用例 | **144/144**（12 配置 × 12 用例） |
| **P3a** | gem5 在线事务协议回环（假 server、纯 C++） | 29/29 |
| **P3b** | 整条链路配 mock gem5（自带字节级参考模型） | 15/15，4KB 突发逐字节一致 |
| **P3b** | **真 gem5**（X86/SE, v25.1.0.1）：gemm 算子，779 笔访存 | 全部经 UCIe 进入 mem_sim，0 越界、0 错误 |
| **RTL P0-P4** | 15/15 计划模块、FDI/AoU、credit、8 parent/8 child、tag/reorder、WData FIFO | lint 0 warning，Verilator 174 项定向检查通过 |
| **RTL P5** | RTL MC 端口连接真实 HBM4 mem_sim | 写回读逐字节一致 |
| **RTL P6** | AXI2Flit/UCIe/RTL Bridge/mem_sim 联合仿真 | 12/12，用例共 55 写、66 读 |
| **RTL P7a** | CommMonitor socket + mock gem5 + RTL Bridge | 15/15，278 个子事务，逐字节一致 |
| **RTL P7b** | gem5 原生 SystemC tester + RTL Bridge + mem_sim | 17/17，176 个 MC 请求，`drained=true`，0 顺序错误 |
| **RTL P7c** | 双 RP NPU/GPU/三源/慢时标 + RTL Bridge | 4/4，全部计算、AXI/UCIe、DRAM/DFI、内存镜像校验通过 |

P7b 中 176 个 MC 请求是长 burst 按 32B 边界聚合后的事务；2 个 memory error 是越界测试的
预期 DECERR。gem5 在最后一个数据响应到达后立即退出，纯 credit 控制帧可能尚在链路
中，因此 `target_idle=false` 不表示数据事务未排空。

P2 的压力重放场景确实走通了错误路径：CRC 错误 71–78 次、实际重传 222–245 次、
`max_outstanding=8` 打满、credit_stalls 数千次；1024 位宽还触发了跨帧续传
（`rx_spanning`/`tx_spanning` 非零）。

### P0b 的负向对照

一个不会失败的测试没有价值。把 `mem_backend.cpp` 里的
`req.decoded = mapper.decode(addr)` 改成 `req.decoded = {}` 后重跑，
P0b 立刻报出 **92 处数据不一致**。这正是它要抓的缺陷：

`MemorySystem::localize_request` 在 `stack_count == 1` 时执行
`req.storage_decoded = req.decoded`（mem_sim `src/core/system.cpp:432`），**原样
拷贝调用方的坐标、不按地址重新解码**。留空（全 0）会让所有 cache line 塌缩到
同一个 `(bank,row,column)`，行缓冲返回上一条线的字节——读回错误数据且不抛异常。

### 地址窗口必须与 gem5 对齐（一个已经踩过的坑）

Bridge 有一个 `[base, base+size)` 的地址窗口，落在窗口外的访问会被预校验直接
拒掉（DECERR），**不进入 mem_sim**。如果窗口与 gem5 实际访问的物理范围不重叠，
结果是：链路机械上完全跑通、gem5 也正常退出，但 `submitted_txns == 0`——
mem_sim 一个字节都没动。在 `--axi-direct-shadow` 下 gem5 仍从 SimpleMemory 拿到
正确响应，程序照常跑完，**表面看完全正常**。

所以 `tb_gem5_full_chain` 里有一条专门的判据：`completed > 0 且 submitted_txns == 0`
即判失败。默认窗口取 `[0, 2 GiB)`，与 `soc_axi.py --memory-size` 的默认值一致
（mem_sim 的 HBM4 单 channel 容量恰好也是 2 GiB）。窗口可用 `--base`/`--size` 覆盖。

## 与 `SimpleBurstMemory` 的接口差异

`MemSimBackend` 的端口、构造签名与 `completed`/`error_responses` 计数器都与
`SimpleBurstMemory` 一致，可直接替换。**唯一差异是它多两个端口**：

```cpp
memory.clk(clk);      // SimpleBurstMemory 是纯 FIFO 驱动的行为模型，没有时钟
memory.rst_n(rst);    // Bridge 后面挂的是 mem_sim，时间轴由 tick 推进
```

时间比例：SystemC 时钟 2 ns（500 MHz），mem_sim HBM4 一个 tick 是 250 ps
（tCK 500 ps ÷ tick_multiplier 2），因此**每个时钟沿推进 8 个 tick**。

## 编译标准与 SystemC

mem_sim 及 `src/mem_backend.cpp` 使用 C++20。SystemC 使用方跟随调用方选择的库，
默认 C++17，通过 `SYSTEMC_CXX_STANDARD` 调整。一个进程只使用一套内核，并保持
1fs 时间基准；外部库的编译器 ABI、标准和关键宏必须与使用方匹配。

`include/mem_backend.h` 不包含 mem_sim 头，保持可供默认 C++17 宿主使用。
无需为引入后端而把 SystemC 使用方全部改成 C++20；若选择 C++20 SystemC，
应同时提供匹配库并重新验证该组合。本轮独立联仿使用仓库 SystemC 2.3.1/C++17。

## 已知限制

### RTL 路径

* 当前固定为 256-bit AoU data 和最大 32B MC transaction；512/1024-bit 尚未实现。
* 下游只有一组 MC req/rsp，不输出 channel/bank/row/column；地址窗口检查和 DRAM
  地址映射仍由 transactor 与 mem_sim 完成。
* RTL 保持每 RP 的响应顺序，不同 RP 可互相绕过；尚未完成 RP_COUNT=4 系统压力回归。
* 只验证启动复位，不支持有在途事务时热复位。
* 当前 64 KiB reorder 数据数组在复位时清零，尚未进行综合、RAM 推断、面积和时序收敛。
* **`UninitializedData` 映射为 AXI OK**。mem_sim 对从未写过的位置返回该状态；当前
  联仿将其视为零初始化读。这是仿真状态到 AXI 状态的有损映射。

### C++ socket 验证路径

以下限制只适用于 `Gem5AxiAgent`/AF_UNIX socket 脚手架，不适用于 gem5 原生
TLM -> AXI256 -> AoU -> RTL 路径：

* socket 在线事务协议不携带 WSTRB，因此部分写会被当成全宽写；RTL AoU 路径本身
  支持 32-bit WSTRB 到逐字节 mask 的转换。
* `directAxiSegment` 同步等待响应时会冻结 gem5 事件队列，使该路径的 MLP 恒为 1；
  gem5 侧 IPC、带宽和延迟直方图不能作为性能结果。
* socket 响应 `status != 0` 会令 gem5 `fatal()`，因此错误路径主要在 Bridge 本侧
  计数并由定向测试验证。
* C++ `MemSimBackend` 参考路径按其提交队列交付完成；RTL 路径使用 per-RP
  `response_order`，两者的性能排序策略不应混为一谈。

## 目录

- `src/`、`include/`：联仿接线、mem_sim 包装和 socket 流量源。
- `native/`：待接入当前公共链路的 RtlAouTarget 候选源码。
- `tb/`、`tests/`：跨组件及真实内存后端测试。
- `scripts/`、`run.sh`、`Makefile`：环境选择与独立验证入口。
- `../../../components/bridge/`：RTL、独立定向测试、结构说明与历史实施计划。
