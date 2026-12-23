# 历史验收记录 · offline-20261022

> 以下周期、分块数和通过情况仅属于 2026 年 10 月的版本。本文提及的旧版附件未随本次源码分发。阶段二的使用方法见[本版 Docker 使用说明](README.md)。

所属项目：离线交付。源码目录：[`offline/`](../../offline/)。

本文汇总 `offline-20261022` 镜像已有的验收记录。运行源码冻结于 `fea18107`，制作快照为 `fa821376`；镜像内的 `SOURCE_VERSIONS.json` 记录了实际源码版本。
镜像名为 `zhongxing-storagestacked:offline-20261022`，平台为 Linux amd64，制作方使用 Docker `29.1.3`。下文依次介绍计算与链路结果、归档和下载检查、兼容性专项及结论范围。
下载入口见[对应 Release](https://github.com/fmq03/StorageStacked/releases/tag/offline-20261022)。

## Benchmark 结果

| 平台 | Benchmark | 输出 | 设备周期 | 原生存储测试 |
|---|---|---|---:|---:|
| gem5 + Vortex SimX | SMOKE | 42 | 866 | 19/19 |
| gem5 + Vortex SimX | TinyLLM | blu | 228085 | 19/19 |
| CoralNPU RTL/Verilator | SMOKE | 42 | 308 | 19/19 |
| CoralNPU RTL/Verilator | TinyLLM | blu | 222187 | 19/19 |

Vortex 当时配置为每个 warp 4 个线程、每个核最多 4 个 warp；模型维度为 8，工作组实际使用 8 个线程和 2 个 warp，在一个 GPU 核上执行。配置容量和工作组实际用量分别核对，详见 `VALIDATION.json` 的 `vortex_simt`。

AXI 完整验收、在线 C ABI、配置检查、错误拒绝以及数值、AXI/VCD、Flit、在线内存检查通过。
设备周期是各模型在对应配置下的计数，不能据此比较跨平台性能或判断硬件实现。

### ARM/GPU 缓存 SMOKE

AArch64 ELF；实际活跃 CPU 数为 4。GPU L1I/L1D 为 2 路、3 周期；L2 已开启，为 8 路、6 周期。
输出 `42`，2,305 笔事务的存储链路检查通过，内存错误为 0。
原镜像的 ARM SE 设备预取遗漏，导致 glibc `memcpy` 中的 `PRFM` 卡住；修复后，同一程序通过验收，实际记录到 5 次设备预取拒绝。
验收脚本要求该计数大于 0。源码集成补丁保存在 gem5 的 `patches/arm_se_device_prefetch.patch` 中。

### CoralNPU 配置矩阵

验收使用 `offline-20261022` 内的六种 RTL 组合。三组 TCM 容量分别搭配关闭和开启 1 KiB L0 两种设置，ITCM 与 DTCM 的读取延迟均为 1 周期。每种组合各执行一次 SMOKE 和 TinyLLM，共 12 个场景。

#### SMOKE

| ITCM / DTCM (KiB) | L0 | 输出 | NPU 周期 | 数值、波形与链路 |
|---|---|---|---:|---|
| 8 / 32 | 关 | 42 | 308 | PASS |
| 8 / 32 | 开 | 42 | 307 | PASS |
| 512 / 512 | 关 | 42 | 308 | PASS |
| 512 / 512 | 开 | 42 | 307 | PASS |
| 1024 / 1024 | 关 | 42 | 308 | PASS |
| 1024 / 1024 | 开 | 42 | 307 | PASS |

#### TinyLLM

| ITCM / DTCM (KiB) | L0 | 输出 | NPU 周期 | 数值、波形与链路 |
|---|---|---|---:|---|
| 8 / 32 | 关 | blu | 222187 | PASS |
| 8 / 32 | 开 | blu | 223375 | PASS |
| 512 / 512 | 关 | blu | 222187 | PASS |
| 512 / 512 | 开 | blu | 223375 | PASS |
| 1024 / 1024 | 关 | blu | 222187 | PASS |
| 1024 / 1024 | 开 | blu | 223375 | PASS |

错误的 TCM 几何配置和 L0 模型均会被拒绝；AXI burst `1/2/4/8/16` 拍检查通过。
使用只读挂载的外部配置，另行通过了 `fetch_l0_enabled=true` 的 SMOKE 验收，输出 `42`。

## 归档、分块与用户入口

- Docker 镜像：44,358,168,460 字节；镜像归档：16,509,120,312 字节。
- 连续 tar 分块：661 块，总计 16,509,255,680 字节；每块上限 25,000,000 字节。
- 已移除交付镜像标签，通过交付 `run.sh` 自动导入归档，并重新执行默认五项：AXI、Vortex SMOKE/TinyLLM、CoralNPU SMOKE/TinyLLM。
- 本次主机保留了其他镜像层，未宣称在空 Docker 数据目录中导入。计算容器使用 `--pull=never --network=none`，只挂载结果目录、只读兼容入口及显式配置文件，不挂载宿主项目源码或工具链。
- 真实分块已通过 `extract.sh` 完整还原，所有交付文件与已验收原归档逐字节一致。
- `DELIVERY.json`、`ACCEPTANCE.json`、`VALIDATION.json` 随解包后的交付目录提供；当时发布目录的 `PACKAGE.json`、`PARTS.tsv`、`SPLIT_ACCEPTANCE.json` 保存发布包信息。

## Docker 兼容专项

5 项预期结果均符合：正常环境下原入口成功；模拟旧版 `clone3=EPERM` 时原入口失败；修复入口在模拟环境和正常环境下均成功；无关的 `getpriority=EPERM` 拒绝仍然生效。
这是在当前 Docker 上模拟旧版限制，并非客户 Docker 20.10 主机上的验收。详情见 `DOCKER_FIX_VALIDATION.json`。

## 公开下载端抽查

从远端新分支克隆到独立目录，在该目录执行仓库根目录的 `download.sh` 和 `run.sh check`。公开 Release 的 8 个元数据文件以及首块、中间块和尾块均下载通过；中间块从 1 MiB 的部分文件续传完成。其余 658 个完整分块由本地复用，因此并非所有分块都从公网重新下载。

全部 661 块均实际解包，所有交付文件与已验收包逐字节一致；独立目录中的根启动入口通过工具/库检查。自动导入及默认五项验收使用前述同一归档的实际结果，不将其重复表述为客户机器验收。详情见 `CLIENT_VALIDATION.json`。

## 范围

Vortex 结果来自 gem5 CPU + Vortex SimX；CoralNPU 使用 RTL 生成的 Verilator 模型。以上结果不包含 FPGA/板卡、综合布局布线、芯片时序或功耗验收；客户主机应以实际运行生成的 `summary.json.passed=true` 为准。
