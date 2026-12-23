# 阶段二 Docker 使用说明

配套源码为 [codex/project-update-20261223](https://github.com/fmq03/StorageStacked/tree/codex/project-update-20261223)，配套发布包为 [offline-20261223](https://github.com/fmq03/StorageStacked/releases/tag/offline-20261223)。请使用这一分支下的脚本、配置和同版镜像。默认分支 `main` 的内容不同。

## 1. 下载并检查环境

在 Linux x86-64 上准备 Git、Bash、curl、tar 和 Docker。下载阶段需要访问 GitHub Release 及其重定向地址。请为分块、解包、Docker 导入和波形留足空间，建议预留 150 GB。先确保当前用户可以正常执行 `docker info`。

```bash
git clone --branch codex/project-update-20261223 --single-branch https://github.com/fmq03/StorageStacked.git
cd StorageStacked
bash download.sh
bash run.sh check
```

已经克隆的用户从仓库根目录执行最后两行。`download.sh` 将文件保存到 `downloads/`，按 `PARTS.tsv` 中的文件名和字节数核对分块，再自动解包。默认每块上限 100,000,000 字节，实际数量和末块大小以本次清单为准。中断后再次执行 `bash download.sh` 可续传。可以用 `STORAGE_DOWNLOAD_JOBS=4 bash download.sh` 并行下载。

已成功解包时可跳过下载步骤。要转移到内网，请复制解包后的 `downloads/zhongxing-storagestacked-offline-20261223/` 整个目录。进入该目录也可执行 `bash run.sh check` 和 `bash run.sh all`。下文的 `--config` 示例使用源码仓库中的相对路径，单独复制离线包时需另带配置文件并调整路径。

本机尚无 `zhongxing-storagestacked:offline-20261223` 时，启动脚本会从归档导入镜像。容器使用 `--pull=never --network=none`。`check` 结束时应看到“工具与库检查通过”，它不会执行 SMOKE 或 TinyLLM。

默认运行上限为 6 个 CPU、12 GiB 内存和 3,600 秒。可按 Docker 服务端资源设置 `STORAGE_CPUS`、`STORAGE_MEMORY` 和 `STORAGE_TIMEOUT`。例如主机只分配了 4 个 CPU，可执行 `STORAGE_CPUS=4 bash run.sh check`。这些限制作用于宿主机上的容器，仿真模型参数仍由 JSON 指定。

## 2. 逐个运行四个任务

在 VS Code 中打开仓库根目录，使用集成终端。下面每条命令都会创建一次独立运行。

```bash
bash run.sh coralnpu smoke --config coralnpu_StorageStacked/user/smoke/config.json
bash run.sh coralnpu llm --config coralnpu_StorageStacked/user/llm/config.json
bash run.sh vortex smoke --config vortex_StorageStacked/user/smoke/config.json
bash run.sh vortex llm --config vortex_StorageStacked/user/llm/config.json
```

默认 SMOKE 将 `41` 加一，要求回读 `42`。TinyLLM 的 `program.prompt` 是 `"red "`，末尾有一个空格。`generated_tokens` 为 3，`kv_cache` 开启，预期生成 `blu`。结果还要通过设备、AXI、波形、Flit 和在线内存检查。

只想按镜像默认配置运行，可用 `bash run.sh smoke` 或 `bash run.sh llm` 分别运行两台设备的同一负载。`bash run.sh all` 还会执行独立 AXI 验收。`bash run.sh test` 调用更完整的回归脚本。需要排查容器环境时可用 `bash run.sh shell`，保留的文件请写入 `/results`。

## 3. 用户配置

`--config` 将宿主机文件只读挂载到容器，运行器保存输入快照。未传此参数时使用镜像内默认值。编辑宿主机源码不会改变已经导入的镜像。做对照实验时保持负载与其他参数一致，每次只改一个字段，保存后重新执行相应命令。

阶段二新增的 19 个字段按平台分为三组。下表中的 `l1i`、`l1d`、`l2` 分别指一级指令缓存、一级数据缓存和二级缓存。

| 对象 | 新增字段 | 使用方法 |
|---|---|---|
| Vortex 主机 CPU，7 项 | `host.isa` 和各层的 `*_ways`、`*_latency_cycles` | 可选 `x86_64` 或 `aarch64`。相联度指每组的路数。延迟分别应用于 tag、data 和 response 阶段。 |
| Vortex GPU，6 项 | `gpu` 各层的 `*_ways`、`*_latency_cycles` | 延迟默认 `"auto"`，随容量推导，也可指定正整数周期。L2 默认关闭，需启用 `gpu.l2_enabled` 才参与访问。 |
| CoralNPU，6 项 | `npu.fetch_l0_enabled`、`fetch_l0_kib`、`itcm_kib`、`dtcm_kib`、`itcm_latency_cycles`、`dtcm_latency_cycles` | L0 默认关闭，开启后容量可设为 1、2、4、8 KiB。ITCM/DTCM 按 8/32、512/512 或 1024/1024 KiB 配对。两路读取延迟独立设为 1 至 256 周期，默认均为 1。 |

镜像制作脚本会为三组 TCM 容量分别准备关闭 L0 和开启 1、2、4、8 KiB L0 的模型，共 15 种组合。ITCM 和 DTCM 的读取延迟在运行时设置。

例如，复制 CoralNPU 的 TinyLLM 配置后，在 VS Code 中把副本的 `npu.itcm_latency_cycles` 从 1 改为 3，保存再运行。

```bash
cp coralnpu_StorageStacked/user/llm/config.json ./llm-itcm3.json
# 在 VS Code 中编辑 llm-itcm3.json 并保存
bash run.sh coralnpu llm --config ./llm-itcm3.json
```

先确认两次都生成 `blu`，再检查实际模型的读延迟和设备周期。NPU 的 `axi.burst_beats` 另可选 1、2、4、8、16，默认 4。Vortex 的 `host.isa` 选择仿真主机的指令集，运行 Docker 的物理主机仍需 x86-64。

## 4. 核对结果与波形

命令结束时打印的 `/results/<运行编号>/summary.json` 是容器路径。宿主机默认为 `results/<运行编号>/summary.json`，可用 `STORAGE_RESULTS_DIR` 更换存放目录。先查看这份总表的 `passed` 和 `cases`，再进入对应设备、任务的子目录。

| 任务 | 在本次运行目录下打开 | 默认输出 |
|---|---|---|
| NPU SMOKE | `coralnpu/smoke/report.md` | `42` |
| NPU TinyLLM | `coralnpu/llm/report.md` | `blu` |
| GPU SMOKE | `vortex/smoke/report.md` | `42` |
| GPU TinyLLM | `vortex/llm/report.md` | `blu` |

每份 `report.md` 旁都有设备级 `summary.json`。检查 `passed` 为 `true`，用 `smoke.output` 或 `llm.generated_text` 确认输出，再读 `devices.cycles`。设备时间以微秒计，等于设备周期数除以设备频率的 MHz 数值。gem5 主机程序耗时还包含调度和等待，不宜与 GPU 内核周期直接比较。

| 文件用途 | CoralNPU 任务目录 | Vortex 任务目录 |
|---|---|---|
| 输入快照 | `config/input.json` | `input.json` |
| 解析后的配置 | `config/resolved.json` | `resolved.json` |
| TinyLLM 数值检查 | `checks/llm_summary.json` | `llm_summary.json` |
| AXI 事件 | `traces/axi_events.csv` | `axi_events.csv` |
| AXI 波形 | `traces/axi_wave.vcd` | `axi_wave.vcd` |

CoralNPU 还可查看 `config/npu_model.json` 核实实际加载的 RTL 参数。查看波形时，在宿主机安装 GTKWave，打开本次任务的 VCD。先定位写地址和写数据，再找到相同地址的读取请求与返回数据。各通道只有在时钟采样沿同时满足 `VALID` 和 `READY` 时才完成一次握手。使用 `axi_events.csv` 对照事务时刻、数据和字节掩码。

## 5. 版本和验收范围

本次运行的结果仅说明所选配置下的模型行为。Vortex 采用 gem5 CPU 和 SimX，CoralNPU 采用 Verilator RTL 模型。板级测试、物理时序和功耗需要另行验证。

制作方使用 `offline/` 下的构建、验证、导出和分块脚本生成发布包，工具链及依赖缓存需要提前准备。历史版本 `offline-20261022` 的数据仅供回顾。本版请以配套 Release 和本机新生成的汇总为准。旧版 Docker 遇到编译进程无法创建的错误时，请查看 [Docker 兼容说明](DOCKER_COMPATIBILITY.md)。

## 制作方如何从上版镜像更新

普通用户只需按上文下载。下面的步骤供维护发布包时使用，要求完整的 Git 历史和本地的 `zhongxing-storagestacked:offline-20261022` 镜像。制作机需要足够的额外空间放置镜像、压缩包与校验副本。编译容器最多使用 108 GiB 内存和 25 个逻辑 CPU，普通仿真使用前文的独立限制。

1. 在干净的发布分支执行 `bash offline/refresh.sh`。脚本依据前次镜像记录的源码提交 `fea18107` 确认运行代码差异，沿用已编译的两种主机 ISA 和 AXI 平台，断网重建 NPU 的 15 种模型。仅用硬链接合并内容相同的只读生成文件，清除临时进程和历史结果，最后导出为单层镜像。
2. 执行 `bash offline/validate.sh`，检查默认回归、ARM 主机与 GPU 缓存配置，以及 L0 为 4 KiB、ITCM 和 DTCM 读延迟分别为 2 和 3 周期的自定义 SMOKE。
3. 运行 `bash offline/export.sh`。脚本保存归档，临时保留备份标签，再通过客户入口自动导入并运行 `all`。也可先用 `--save-only` 导出，待上一步通过后再用 `--verify-only` 导入。
4. 执行 `bash offline/split-release.sh`，再用 `python3 offline/verify-split.py offline/dist/zhongxing-storagestacked-offline-20261223-100MB --output offline/.build/restored` 解包逐文件对照。只有准备好对应分支的 GitHub Release 草稿且拥有写权限时，才使用 `offline/upload-release.py` 上传。公开前核对分块文件名、大小、状态与验收记录。
