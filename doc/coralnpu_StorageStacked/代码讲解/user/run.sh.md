# run.sh：怎样编译、仿真和检查一个项目

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
源码：[user/run.sh](../../../../coralnpu_StorageStacked/user/run.sh)。

`user/run.sh` 将一次任务的配置解析、编译、仿真和结果检查串成完整流程。理解脚本时，先确认任务名及路径，再跟踪各阶段调用，最后查看失败处理与产物位置。

## 用户输入

在原项目的 `user/` 下使用：

```bash
./run.sh smoke
./run.sh llm
./run.sh smoke --config config.json --output result/check
./run.sh llm --test
```

第一个参数指定 `user/` 下的项目目录。脚本会检查目录中是否有 `src/Makefile`。
`--config` 和 `--output` 都相对于选中的项目目录，而非当前 shell 目录。
默认配置是 `config.json`，默认输出为带时间戳的新 `result/` 子目录。
已存在的运行目录不会被默默覆盖；再次使用自定义名称时应换一个新名称。

## 脚本运行时依次做什么

| 位置或阶段 | 作用 |
| --- | --- |
| 参数解析 | 读取项目名、配置和输出选项，拒绝多个项目名、非法名称和未知选项。 |
| 环境准备 | 切换至仓库根目录，加载 `coralnpu/runtime/environment.sh`，确定内部 Python 和工具。 |
| `prepare` | 校验相对路径和配置。填写 `npu` 中省略的默认值，检查 L0 容量、TCM 容量组合和两项读延迟，创建结果目录并写入 `input.json`。 |
| 编译 | 持有独占构建锁，调用项目 Makefile，按所选 TCM 容量生成 `build/program.elf`。 |
| `resolve` | 按取指 L0 开关和生效容量、TCM 容量以及链路参数准备运行器，保存 `resolved.json`、`environment.json`、`build/rtl.json` 和 `build/model_parameters.h`。 |
| `simulate` | 执行 `coralnpu_sim resolved.json .`，核对加载的 RTL，设置 ITCM 和 DTCM 读延迟，写出 `npu_model.json` 后加载 ELF。 |
| `validate` | 对照 `resolved.json` 和 `npu_model.json` 检查模型参数，校验计算结果、AXI、UCIe 与 MEMSIM 链路，生成 `summary.json` 与 `report.md`。 |
| `finish` | 根据退出状态和校验结果整理文件，打印 PASS 或保留失败阶段。 |

首次使用某个硬件组合时，运行入口可能需要编译设备库。只改变读取周期数时可复用原模型。具体选择逻辑见 [rtl_build.py](../../../../coralnpu_StorageStacked/coralnpu/runtime/rtl_build.py)，运行参数由 [session.py](../../../../coralnpu_StorageStacked/coralnpu/runtime/session.py) 解析并保存。

## 构建时等待、出错和测试怎么处理

构建锁防止运行期间的平台文件被另一个构建替换。构建需要独占访问，仿真阶段使用共享锁。
`stage` 依次为 build、simulate、validate，出错时保留失败阶段和已经产生的日志。
INT/TERM 信号分别转换为退出码 130/143，再进入统一收尾流程。

`--test` 转入内部回归入口，将所选项目的默认场景运行一次，并完成相关验收；不能与自定义配置或输出路径一起使用。
添加新项目时，入口通过目录、JSON 和 Makefile 识别它；若引入新的任务类型，还需要让内部配置与校验逻辑支持其约定。

## 运行后保存什么

在 `user/项目/result/运行目录/` 中，`config/input.json` 保存输入，`config/resolved.json` 保存运行参数，`config/npu_model.json` 记录实际模型和读延迟。`logs/` 中的 `build.log`、`run.log`、`validation.log` 分别记录编译、仿真和校验过程。`checks/completion.json` 记录设备完成状态，顶层的 `summary.json` 和 `report.md` 给出完整校验结果。

更详细的文件分类见 [SMOKE 输出](smoke/result/README.md) 与 [LLM 输出](llm/result/README.md)。

```mermaid
flowchart TD
  A["项目名 + config.json"] --> B["prepare：固定输入"]
  B --> C["编译用户程序"] --> D["resolve：选择模型与运行器"]
  D --> E["simulate：运行并记录访存"] --> F["validate：核对数据和协议"]
  F --> G["finish：报告与 PASS/FAIL"]
  C -->|失败| G
  E -->|失败| G
```

## 这条命令会读写哪些路径

假设在原项目 `user/` 执行：

```bash
./run.sh smoke --config slow.json --output result/slow-01
```

脚本选择 `user/smoke`；prepare 读取 `user/smoke/slow.json`，
创建 `user/smoke/result/slow-01`，保存本次 `input.json`。
进入 `src/` 编译时，它传入的 CONFIG 是 `../result/slow-01/input.json`，
OUT 是 `../result/slow-01/build`。两者都以 `src/` 为起点。归档后从 `user/smoke/result/slow-01/config/input.json` 查看输入。

`--config` 不能写绝对路径，也不能用 `../` 越出任务目录。
如果配置不合法，可能在创建结果目录之前就退出，此时应先看终端报错。

## 几行 Bash 是怎样工作的

| 写法 | 作用 |
|---|---|
| `"$@"` | 原样转发传给脚本的多个参数，保留参数边界 |
| `source ...environment.sh` | 把工具环境加载到当前脚本 |
| `exec 9>...build.lock` | 打开一个文件，供后续 flock 协调构建与运行 |
| `flock -x 9 / -s 9` | 独占锁 / 共享锁；避免运行时平台被替换 |
| `>日志 2>&1` | 把普通输出和报错都写入该日志 |
| `trap finish EXIT` | 离开脚本时统一整理结果与退出码 |

等待构建锁时，终端可能暂时没有新输出。先确认是否有另一项构建或仿真占用平台。
当前命令无 --input 事务选项；它执行的是 C++ 用户任务。

## 出错后先查哪里

- `build`：读 build.log，先修编译或平台就绪问题。
- `simulate`：读 run.log 和 completion，判断加载、设备运行还是超时。
- `validate`：读 validation.log/verification.log，寻找数据、协议或波形的第一处失败。

finish 不能把尚未形成通过 summary 的运行标成 PASS。
即使设备自己宣布完成，脚本仍会等独立校验给出最终结论。
