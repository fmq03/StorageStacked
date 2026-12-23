# build.sh：第一次构建和重新构建

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../coralnpu_StorageStacked/)。
源码：[build.sh](../../../coralnpu_StorageStacked/build.sh)。

`build.sh` 负责准备 CoralNPU 仿真平台，并编译自带用户程序。它先确认公共存储源码的位置，再处理平台构建和用户编译。下文按输入、执行步骤、产物及排错方法说明脚本。

## 输入与输出

输入是构建选项和 `coralnpu/runtime/paths.json` 中的工具、依赖配置。
用户常用选项为 `--storage`、`--jobs`、`--test`；参数由内部构建脚本解析。
`--storage` 使用相对于仓库根目录的路径，`--jobs` 支持 1..128。

输出包括 CoralNPU 运行库、存储平台、`coralnpu_sim` 和两个示例的 `program.elf`。
平台缓存放在 `coralnpu/.cache/`，示例编译出的文件放在各自的 `user/项目/result/build/`。

## 脚本逐段做什么

| 代码段 | 含义 |
| --- | --- |
| `set -euo pipefail` | 命令执行失败、变量未定义或管道返回错误时，立即停止构建。 |
| `cd ... BASH_SOURCE[0]` | 将脚本所在的仓库根目录设为工作目录，不依赖调用脚本时所在的目录。 |
| `--help / -h` 分支 | 将帮助选项转交给 coralnpu/runtime/build.sh 处理。 |
| `mkdir -p coralnpu/.cache` | 创建构建缓存和日志目录（若目录尚不存在）。 |
| 内部构建调用 | 将所有参数传给内部构建脚本，并把标准输出和错误输出写入 last-build.log。 |
| 成功分支 | 显示完整构建日志的最后 2 行。 |
| 失败分支 | 显示日志的最后 25 行及日志文件位置，然后返回退出码 1。 |

## 内部构建负责什么

构建脚本检查公共 AXI 项目、保存相对路径设置并准备工具。[build.py](../../../coralnpu_StorageStacked/coralnpu/runtime/build.py) 构建公共存储库，按 `smoke` 和 `llm` 各自的配置准备设备库、链接运行器，再编译用户程序。

[rtl_build.py](../../../coralnpu_StorageStacked/coralnpu/runtime/rtl_build.py) 选择与 TCM 容量和取指 L0 匹配的设备库。ITCM 与 DTCM 有 8/32、512/512 和 1024/1024 KiB 三组容量。每组可关闭 L0，或开启 1、2、4、8 KiB 的 L0。构建脚本只处理所选组合，平台缓存位于 `coralnpu/.cache/build/rtl/`。设备模型启用 RVV 和浮点运算，TinyLLM 线性层使用 RVV FP32 指令。
路径变更时会处理相关可重建缓存。加入 `--test` 后执行一次平台回归，SMOKE 和 LLM 的默认场景各运行一次；普通构建完成后，用户通过 `user/run.sh` 选择运行项目。

外层入口负责准备构建环境并整理日志。各用户项目要编译哪些源码，则由对应的 `src/Makefile` 决定。

```mermaid
flowchart LR
  A["build.sh 参数"] --> B["coralnpu/runtime/build.sh"] --> C["工具与依赖"] --> D["平台 + 用户 ELF"]
  B --> E["coralnpu/.cache/last-build.log"]
  D --> F["可选回归测试"]
```

## 常用命令

在原仓库根目录执行：

```bash
./build.sh --storage ../axi_StorageStacked --jobs 12
./build.sh --test
cd user
./run.sh smoke
```

## 第一次构建和以后运行的区别

`build.sh` 负责准备公共平台，让编译器、设备模型和存储库能一起工作。
`user/run.sh` 负责具体一次任务，包括新建结果目录、运行和验收。
构建完成后看到 ELF，只说明程序文件已经产生，仍需执行任务得到实际输出。

在原项目根目录，可以按以下顺序操作：

```bash
./build.sh --help
./build.sh --storage ../axi_StorageStacked --jobs 4
./user/run.sh smoke
```

`--storage` 从仓库根目录解析；上例指向旁边的公共存储目录。
`--jobs 4` 限制现实机器上的并行编译任务数。它不改变模拟处理器核数。

## 改了哪些文件需要重新构建

| 改动 | 推荐操作 |
|---|---|
| 用户输入或用户 C++ 程序 | 重新运行对应的 `user` 项目 |
| L0 开关、启用时的 L0 容量、TCM 容量组合 | 修改任务的 `config.json` 后运行 `./user/run.sh 项目名`，入口自动选择或构建所需模型 |
| ITCM 取指延迟、DTCM 数据读取延迟 | 重新运行任务。相同结构的 RTL 可复用，延迟在加载 ELF 前配置 |
| integration、设备源码、公共 AXI/内存源码 | 执行根目录构建，再运行相关检查 |
| 仓库移动位置、依赖路径改变 | 重新保存相对路径并构建 |
| 想做完整平台回归 | `./build.sh --test` |

配置切换与源码编辑有区别：自动平台检查识别配置，不保证识别所有源码变动。
修改平台实现后不要只靠旧缓存运行。

## 构建失败先查哪里

本外层脚本把内部构建输出写入 `coralnpu/.cache/last-build.log`。
终端末尾几行只是摘要；查编译失败应打开完整日志，从最早的实际错误看起。
`--help` 直接转交内部入口，不会启动整套编译。

工具还没准备齐时，离线开关不能凭空补齐依赖。
首次准备环境与日常重跑的工作量不同；应按报错定位缺少的工具或文件。
