# StorageStacked

StorageStacked 已打通**无需 gem5 的 RTL → HIF → HBM4 仿真链路**。独立 AXI 应用、Vortex/gem5 和 CoralNPU 仍沿用原默认链路。

```text
新增联调   AXI256 → AXI2Flit RTL → UCIe v1.2 → Flit2HIF RTL → hif2mc → mem_sim
默认链路   AXI256 → AXI2Flit SystemC → 原 UCIe → AouTarget → MemSimBackend → mem_sim
```

## 与原 main 的区别

本次合入 [`integrate/gmx-main`](docs/gmx-integration.md) 的存储更新，并从 `axi2flit_delivery_20261210.tar.gz` 引入两端 RTL、配套 UCIe 与测试。

| 范围 | 合并前的 `main`（`617d637f`） | 当前 `main` |
|---|---|---|
| AXI2Flit 与 UCIe | SystemC 版 AXI2Flit 和原 UCIe | 保留原版，新增 [AXI2Flit 和 Flit2HIF RTL](components/axi2flit/rtl/README.md) 及[配套 UCIe v1.2](components/ucie-model/variants/rtl_delivery/README.md) |
| HIF 接入 | 未接入 HIF | 合入 GMX 的 [hif2mc](integration/tests/hif_memsim/README.md)，已从 Flit2HIF 接通 `mem_sim` |
| 内存后端 | `mem_sim` 已有 MC 和行为级 PHY | 新增自动自刷新与唤醒、自刷新能耗和写延迟统计。DFI 仍为行为级，未实现完整引脚接口 |
| GMX Bridge | 无此模块 | 保留 AoU 直连 MC 的代码和[独立联仿](integration/tests/bridge_chain/README.md)，HIF 链路不使用它 |
| 共享存储代码 | 位于 `axi_StorageStacked/` | 移至根目录 [integration/](integration/README.md)，三个运行入口共用 |

**本次未合入**

- `v2` 的目录重构和阶段二分支 `codex/project-update-20261223` 的更新。
- 交付包中的历史结果、LLM 基准和独立分发脚本。

## 无 gem5 的 RTL 链路

按[开发约定](docs/development.md)准备工具链后，在仓库根目录执行。两项联调需单独运行，`./accept.sh` 不覆盖它们。

```bash
bash integration/run.sh rtl memsim  # hif2mc + mem_sim（单通道 HBM4）
bash integration/run.sh rtl fl      # 交付包的 HIF 控制器行为模型
```

HBM4 联调的 16 个场景均无数据错误。满载混合读写时仍观察到读响应长时间等待，详见[组件自测与联调记录](integration/tests/rtl_delivery/README.md)。

## 模块

<details>
<summary>展开查看模块职责、文档与测试入口</summary>

| 模块 | 职责 | 文档 | 测试入口 |
|---|---|---|---|
| mem_sim | 在线内存与 DRAM/DFI 模型 | [说明](components/mem_sim/README.md) | CTest / `make test` |
| AXI2Flit | AXI 与 AoU/Flit 转换 | [说明](components/axi2flit/README.md) | `make preflight` |
| AXI2Flit / Flit2HIF RTL | 12 月 10 日交付的两个独立端点 | [RTL 自测](components/axi2flit/rtl/README.md) | `make -C components/axi2flit rtl-axi2flit rtl-flit2hif` |
| UCIe | 双向链路、重试与 PHY 行为模型 | [说明](components/ucie-model/README.md) | `make validate` |
| Bridge RTL | AoU FDI 与 MC 请求/响应转换 | [说明](components/bridge/README.md) | `make rtl-test` |
| HIF 适配器 | 按周期 HIF 行为与抽象后端接口 | [说明](components/hif2mc/README.md) | CTest |
| 共享存储集成 | 链路装配、适配和跨模型验证 | [说明](integration/README.md) | `bash integration/run.sh help` |
| 独立 AXI 驱动 | JSON 激励、独立运行和应用验收 | [说明](axi_StorageStacked/README.md) | `./axi_StorageStacked/run.sh test` |
| Vortex/gem5 | 主机、GPU 和公共存储联合运行 | [说明](vortex_StorageStacked/README.md) | `./vortex_StorageStacked/build.sh --test` |
| CoralNPU | NPU RTL 与公共存储联合运行 | [说明](coralnpu_StorageStacked/README.md) | `./coralnpu_StorageStacked/build.sh --test` |

负责人以各模块 README 和维护者确认为准。

</details>

## 原生开发

```bash
./axi_StorageStacked/run.sh setup
./axi_StorageStacked/run.sh build
./axi_StorageStacked/run.sh test
./vortex_StorageStacked/build.sh --storage ../integration --test
./coralnpu_StorageStacked/build.sh --storage ../integration --test
```

独立运行使用各入口自己的配置和 SystemC 环境。Vortex 使用 gem5 内置 SystemC；CoralNPU 和独立链路可选择兼容的 Accellera 环境，同一进程只使用同一套内核。

```bash
./axi_StorageStacked/run.sh run --input axi_StorageStacked/examples/roundtrip.json
./vortex_StorageStacked/user/run.sh smoke
./vortex_StorageStacked/user/run.sh llm
./coralnpu_StorageStacked/user/run.sh smoke
./coralnpu_StorageStacked/user/run.sh llm
./accept.sh
```

以新结果目录的 `summary.json` 和实际数据、协议、计算检查判断是否通过。

## 文档与交付

- [运行与调试地图](docs/run-map.md)、[目录归属](docs/layout.md)。
- [文档导航](docs/README.md)、[架构](docs/architecture.md)、[接口](docs/interfaces.md)、[开发约定](docs/development.md)。
- Docker 用于交付，使用方式见 [交付说明](delivery/README.md)。克隆后的交付包装入口位于 `delivery/clone/`，下载与结果仍位于仓库根的 `downloads/` 和 `results/`。
- 各组件历史导入保留在 `archive/*/before-monorepo` 分支；历史交付记录位于 `delivery/records/`。
