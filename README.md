# StorageStacked 阶段二

用同一套 AXI256 → AXI2Flit → UCIe → 在线内存模型，分别运行 CoralNPU 的 Verilator RTL 模型和 gem5 主机驱动的 Vortex SimX GPU。两套仿真各自维护内存状态。SMOKE 用于确认写入与读回，TinyLLM 用于检查多步推理、向量计算和访存。

## 从 GitHub 启动

阶段二的源码分支为 `codex/project-update-20261223`，配套镜像见 [offline-20261223 Release](https://github.com/fmq03/StorageStacked/releases/tag/offline-20261223)。默认分支 `main` 与本次交付版本不同。三个项目已在同一仓库中，无需初始化子模块。

在 Linux x86-64 主机准备好 Git、Bash、curl、tar 和可用的 Docker 服务。已经克隆对应分支的用户可直接在仓库根目录的 VS Code 终端执行最后两行。

```bash
git clone --branch codex/project-update-20261223 --single-branch https://github.com/fmq03/StorageStacked.git
cd StorageStacked
bash download.sh
bash run.sh check
```

下载脚本支持断点续传，完成后自动解包。首次启动自动导入镜像，仿真容器断网运行。`check` 只检查工具和动态库。继续逐条运行四个任务，显式传入当前仓库中的配置。

```bash
bash run.sh coralnpu smoke --config coralnpu_StorageStacked/user/smoke/config.json
bash run.sh coralnpu llm --config coralnpu_StorageStacked/user/llm/config.json
bash run.sh vortex smoke --config vortex_StorageStacked/user/smoke/config.json
bash run.sh vortex llm --config vortex_StorageStacked/user/llm/config.json
```

| 任务 | 默认输入 | 预期结果 | 设备汇总中的字段 |
|---|---|---|---|
| SMOKE | 整数 `41` | `42` | `smoke.output` |
| TinyLLM | `"red "`，末尾有一个空格，生成 3 个字符 | `"blu"` | `llm.generated_text` |

每条仿真命令单独生成一个目录。终端最后打印的 `/results/<运行编号>/summary.json` 对应宿主机的 `results/<运行编号>/summary.json`。先核对顶层 `passed` 为 `true`，再沿 `cases` 中的 `summary` 相对路径打开设备汇总，并查看同目录的 `report.md`。波形、周期和计算结果的核对方法见[离线使用说明](doc/离线交付/README.md)。

## 阶段二改了什么

相对[阶段一的默认配置](doc/coralnpu_StorageStacked/07-项目更新说明.md)，两个平台合计新增 19 个配置字段。SMOKE 和 TinyLLM 共享同一类硬件参数。

| 配置入口 | 新增字段 | 可调内容 |
|---|---:|---|
| [Vortex 主机 `host`](vortex_StorageStacked/user/llm/config.json) | 7 | 主机指令集、L1I/L1D/L2 各自的相联度与阶段延迟 |
| [Vortex 设备 `gpu`](vortex_StorageStacked/user/smoke/config.json) | 6 | L1I/L1D/L2 各自的相联度与访问周期 |
| [CoralNPU `npu`](coralnpu_StorageStacked/user/llm/config.json) | 6 | 取指 L0 的开关和容量、ITCM 与 DTCM 各自的容量和读取周期 |

修改本地配置后，保存文件并重新执行带 `--config` 的命令。容器使用镜像内的源码和工具链。要验证源码变更，请按各项目的原生构建说明重新编译。

## 在 VS Code 中核对配置和波形

在宿主机准备好 Python 3。运行 `python3 demo/compare_configs.py` 可将阶段一的五份配置与当前文件逐份比较。使用随仓库提供的默认值时，旧配置补齐默认字段后与当前配置一致。修改配置前运行这一步，便于保留对照。

以刚完成的 GPU TinyLLM 为例，在仓库根目录执行以下命令。最后一行需要可用的图形桌面和 GTKWave。

```bash
R=$(ls -dt results/*/vortex/llm | head -1)
echo "$R"
python3 demo/inspect_run.py "$R"
python3 demo/check_llm.py "$R"  # 仅 TinyLLM，独立复算并对照原始读回
bash demo/wave.sh "$R"
```

确认 `R` 的运行编号与刚才的终端输出对应。检查其他任务时，SMOKE 请跳过 check_llm.py。把 `vortex/llm` 换为 `vortex/smoke`、`coralnpu/smoke` 或 `coralnpu/llm`。波形脚本默认自动选取视图，也可在 `"$R"` 后追加适用的 `npu-read`、`gpu-write` 或 `cp-read`。

## 源码与文档

- [Docker 启动入口](offline/entrypoint.py)调度任务并导出结果。`bash run.sh all` 按镜像默认配置依次运行独立 AXI 验收和四个设备任务。
- [CoralNPU](doc/coralnpu_StorageStacked/README.md) 可从 [TinyLLM 程序](coralnpu_StorageStacked/user/llm/src/) 跟到 [RTL 集成](doc/coralnpu_StorageStacked/代码讲解/integration/README.md)和[结果核对](coralnpu_StorageStacked/coralnpu/runtime/verify.py)。
- [Vortex](doc/vortex_StorageStacked/README.md) 可从 [TinyLLM 主机与内核](vortex_StorageStacked/user/llm/src/) 跟到 [gem5 集成](doc/vortex_StorageStacked/代码讲解/integration/README.md)和[结果核对](vortex_StorageStacked/third_party/gem5/runtime/verify.py)。
- [AXI 存储](doc/axi_StorageStacked/README.md)说明独立运行和协议检查。其他资料见[文档目录](doc/README.md)与 [VS Code 配置](doc/公共说明/VSCode使用说明.md)。
