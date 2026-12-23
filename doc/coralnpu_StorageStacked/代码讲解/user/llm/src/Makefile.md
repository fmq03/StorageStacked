# Makefile：用户程序怎样编译

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../../../coralnpu_StorageStacked/)。
源码：[user/llm/src/Makefile](../../../../../../coralnpu_StorageStacked/user/llm/src/Makefile)。

这份 Makefile 指定 CoralNPU 用户任务的源文件，并调用 SDK 规则生成可执行程序。下文先解释变量与 `include` 的作用，再说明输入、产物、SDK 路径及单独构建方法。

## 每一项的作用

| 变量 | 取值 | 作用 |
| --- | --- | --- |
| `SOURCES` | `tinyllm.cpp` | 需要编译的 CoralNPU C++ 源文件 |
| `MODEL_HEADER` | `tinyllm.h` | 包含模型结构、权重和布局元数据，供编译及模型校验使用 |
| `SDK` | `../../../coralnpu/sdk` | SDK 公共编译规则所在目录；路径从当前 `src/` 目录计算 |

## include 做什么

最后一行 `include $(SDK)/app.mk` 将 SDK 的编译规则纳入当前 Makefile。
这个文件只声明本项目有哪些输入，编译器选择、生成配置头文件和镜像处理由公共规则完成。
新项目沿用这份结构，修改源码文件列表即可复用编译流程。

## 输入与输出

输入包括当前 `src/` 中的源码、`CONFIG` 指定的 JSON 和 SDK 构建规则。

输出为 `program.elf`，即 CoralNPU 执行的 RISC-V 设备程序。

`CONFIG` 默认取 `../config.json`，`OUT` 默认取 `../result/build`。
`run.sh` 会改为传入本次运行的 `input.json`，并将产物放入本次结果目录的 `build/`。
[compile.py](../../../../../../coralnpu_StorageStacked/coralnpu/runtime/compile.py) 从 `program` 生成 `project_config.h`，并把 `npu.itcm_kib` 和 `npu.dtcm_kib` 传给 `coralnpu_v2_binary`，使 ELF 链接布局与设备的片上存储容量一致。L0 由运行入口选择的设备模型实现，两项 TCM 读延迟在启动仿真时设置。

## 怎样单独构建

在原项目的本目录执行：

```bash
make CONFIG=../config.json OUT=../result/build
```

前提是已在仓库根目录运行过 `build.sh`，平台工具已经准备好。
单独 make 只编译；完整运行与结果检查通过 `user/run.sh` 完成。

```mermaid
flowchart LR
  A["源码列表与模型头文件"] --> C["Makefile + SDK/app.mk"]
  B["CONFIG 指定的 JSON"] --> C
  C --> D["生成 project_config.h"] --> E["编译与链接"]
  E --> F["OUT 指定的目录"]
```

## 用目录层数算一次 SDK 路径

当前文件位于 `user/llm/src/`。
三个 `..` 依次回到 llm、user、仓库根目录，再进入 SDK。
所以复制新任务时，只要仍是 `user/新任务/src/`，这个相对层数不变。

`SOURCES` 列出设备程序源码，SDK 用 CoralNPU 工具链编译，产生 RV32 的 `program.elf`。

Makefile 中 `:=` 表示给变量赋值，`$(变量名)` 取变量的内容。
`include` 是把公共构建规则读进来；真正编译用的参数在 SDK 后端继续生成。

## CONFIG 与 OUT 的一次实际展开

从 src 看，`CONFIG=../result/first/input.json` 指向本次固定输入；
`OUT=../result/first/build` 指向本次产物目录。
这是编译阶段使用的路径。运行结束后，`input.json` 归入 `../result/first/config/`，ELF 保留在 `../result/first/build/`。

`project_config.h` 来自 JSON，CoralNPU 在内部 `coralnpu/sdk/staging/` 生成它，再编译设备 ELF；它不属于用户需要维护的源码。
若生成的 prompt 或 token 数量与预期不同，先检查 `config/input.json` 中的 `program` 字段。
LLM 的 `MODEL_HEADER` 必须指向 src 内的模型头文件；
增加新 .cpp 时，也要把它加入相应的源码变量，不能只把文件放进目录。
