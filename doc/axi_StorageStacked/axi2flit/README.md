> 本目录存放 axi_StorageStacked 的桥接组件。链路实现在同级目录 `ucie-model` 中维护。

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/axi2flit/`](../../../axi_StorageStacked/axi2flit/)。

> 公共帧格式位于 `../protocol/include`。整机由 CoralNPU RTL 驱动在线 mem_sim，详见[项目入口](../项目说明.md)。
> 下文的 SimpleBurstMemory 用于桥自身的独立测试。

# AXI2FLIT

AXI2Flit 是使用 C++17 和 SystemC 实现的双向协议桥，配有用于检查桥、链路和存储响应的测试环境。一次访问中，桥先将 AXI 请求编码为消息，再通过 UCIe 行为链路发送到存储端；存储完成后，状态和读数据沿原路径返回 AXI B/R 通道。

下文先说明桥的能力和接口边界，再介绍构建、运行和相关文档。

```text
AXI 激励 ⇄ Axi2Flit ⇄ UcieAouAdapter ⇄ UcieLink ⇄ AouTarget ⇄ SimpleBurstMemory
         AXI 信号       帧握手          帧 FIFO             突发事务 FIFO
```

## 能力与边界

- SoC 侧：AXI 五通道信号接口，64 位字节地址、10 位 ID、16 位 USER，数据宽度支持 256/512/1024 位。
- 传输：支持按 SIZE 对齐且不跨 4KB 的 INCR 突发、字节选通和窄访问；每笔最多 256 拍，同时受 4KB 边界限制。
- 桥内部：支持 1～4 个资源平面、按类型进行 credit 流控、跨帧续传和双向背压。
- 存储侧：通过 FIFO 传递完整突发请求和响应。简单内存保存实际字节数据，支持读写、掩码和错误响应。
- 全链路：实例化 UcieLink，包含链路训练、行为物理层、CRC 和重放，并生成 AXI 波形、事务记录和自动检查结果。

本目录提供时钟驱动的桥、事件驱动的链路和事务级存储联合行为仿真。桥本身不包含 RTL 实现、DRAM 引脚时序、独占访问执行、原子操作或运行期间对单端进行热复位。项目级计算端使用 CoralNPU RTL 生成模型。链路帧头和 CRC 的具体行为见字节格式文档。

## 主机与存储接入入口

| 接入方 | 当前可连接的边界 | 首先阅读 |
|---|---|---|
| SoC/主机开发者 | `Axi2Flit` 的 AXI 从机端口：AW/W/AR 输入，B/R 输出 | [SoC 侧接口对接表](SoC侧接口对接表.md) |
| 存储开发者 | `AouTarget.mem_req/mem_rsp`，整突发 `SimpleMemRequest/Response` FIFO | [存储侧接口对接表第 1～3 节](存储侧接口对接表.md) |
| 联合仿真顶层开发者 | 项目主程序位于 `../examples/axi_storage.cc`；组件测试见 `tb_full_link.cpp` | [联合仿真接入指南](全链路联合仿真接入指南.md) |

项目级适配已实现：`../examples/axi_storage.cc` 将文件输入转换为 AXI256 信号；外部处理器驱动可通过公开信号端口接入，`../storage_axi/memsim_backend.cc` 连接在线 mem_sim。`UcieAouAdapter` 是桥与 UCIe 之间的内部适配器。SimpleBurstMemory 仅用于本目录的组件测试，不能用于项目级计算和访存验收。

## 构建与运行

构建需要 g++、make 和 C++17 版 SystemC。默认安装路径为 `$HOME/.local/systemc-2.3.4-cxx17`，可通过 `SYSTEMC_HOME` 覆盖。生成波形页面需要 Python 3 标准库。查看原始 VCD 可使用 GTKWave。

整机运行和验收需在仓库根目录执行 `./run.sh run` / `./run.sh test`。以下组件测试命令需在 `axi2flit/` 目录执行：

```bash
# 桥功能与性能测试，可独立于 UCIe 模型运行。
make test-all
make -C systemc report

# 组件全链路测试使用同仓库的 UCIe 源码。
make full-link
make full-link-all
make full-link-negative

# 从默认全链路测试生成的 VCD 创建波形页面。
make full-link-wave
```

链路模型默认位于同仓库的 `../ucie-model`，路径约定见[接入说明](systemc/integration/README.md)。组件测试更换位置可执行：

```bash
make UCIE_DIR=/work/models/ucie-model full-link-all
make SYSTEMC_HOME=/work/systemc UCIE_DIR=/work/models/ucie-model preflight
```

`UCIE_DIR` 的相对路径以 `systemc/` 为基准。`preflight` 运行桥和链路组件回归，`full-link-all` 运行实际链路与存储的联合功能回归。两者需分别执行。

产物位于 `systemc/sim/`。`perf_report.txt` 是基于简化链路的桥性能报告；`full_link_*.log/.csv/.vcd` 记录全链路功能结果。性能报告不能代替全链路持续带宽测量。

## 目录与文档

| 路径 | 内容 |
|---|---|
| `systemc/include/`、`systemc/src/` | 接口、消息编码、credit 管理和桥实现 |
| `systemc/integration/` | 链路适配器、响应端、简单存储及依赖补丁 |
| `systemc/tb/` | 桥、组件、性能和全链路测试 |
| `systemc/scripts/` | 波形页面生成工具 |
| `systemc/sim/` | 可再生的构建与仿真产物 |

- [设计文档](systemc/design.md)：模块职责、握手、容量和顺序规则。
- [字节格式与接口](systemc/wire_contract.md)：消息、帧头、物理布局和接线约定。
- [SoC 侧接口对接表](SoC侧接口对接表.md)：端口方向、字段、窄访问、握手和主机接入职责。
- [存储侧接口对接表](存储侧接口对接表.md)：请求与响应字段、功能、单 RP 简化方案及外部存储模型映射。
- [验证文档](systemc/verification.md)：测试范围、判据、性能口径和验证边界。
- [全链路使用说明](UCIe全链路仿真计划与使用.md)：场景配置、产物说明和波形判读。
- [全链路联合仿真接入指南](全链路联合仿真接入指南.md)：CoralNPU 原生接口、独立 SystemC 调度、在线 mem_sim 接入和验收。
- [接入与交付说明](systemc/integration/README.md)：依赖安装和路径迁移。
