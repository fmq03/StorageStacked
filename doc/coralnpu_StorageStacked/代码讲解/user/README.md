# CoralNPU：用户程序怎么配置和运行

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
源码：[user](../../../../coralnpu_StorageStacked/user)。

CoralNPU 用户任务位于源码的 `user/`。通常先修改 `config.json`，再按需调整 `src/`，最后用 `run.sh` 完成编译、运行和检查。

每个任务的 `config.json` 都有独立的 `npu` 对象。`clock_mhz` 设置频率，`fetch_l0_enabled` 和 `fetch_l0_kib` 设置取指缓存，`itcm_kib` 和 `dtcm_kib` 选择片上存储容量，`itcm_latency_cycles` 和 `dtcm_latency_cycles` 分别指定取指和数据读取的周期数。只调整这些参数时，编辑任务配置并执行 `./run.sh 任务名` 即可。

## 按文件找说明

| 文件 | 用途 |
| --- | --- |
| [run.sh.md](run.sh.md) | 选择项目，完成编译、运行、校验和结果归档 |
| [.gitignore.md](.gitignore.md) | 忽略生成结果和 Python 缓存 |
| [smoke/config.json.md](smoke/config.json.md) | 该负载的全部用户配置 |
| [smoke/src/Makefile.md](smoke/src/Makefile.md) | 声明源码和公共编译规则 |
| [smoke/src/smoke.cpp.md](smoke/src/smoke.cpp.md) | NPU 加一程序 |
| [smoke/result/README.md](smoke/result/README.md) | 生成输出按文件类型解释 |
| [llm/config.json.md](llm/config.json.md) | 该负载的全部用户配置 |
| [llm/src/Makefile.md](llm/src/Makefile.md) | 声明源码和公共编译规则 |
| [llm/src/tinyllm.cpp.md](llm/src/tinyllm.cpp.md) | NPU 字符 Transformer |
| [llm/src/tinyllm.h.md](llm/src/tinyllm.h.md) | 模型结构、权重和布局 |
| [llm/result/README.md](llm/result/README.md) | 生成输出按文件类型解释 |
| [burst/README.md](burst/README.md) | 原生 16 字节请求的 1/2/4/8/16 拍 AXI、掩码与边界检查 |

## 运行顺序

```mermaid
flowchart TD
  A["用户 JSON"] --> B["SDK 生成配置头文件"]
  C["smoke.cpp 或 tinyllm.cpp + tinyllm.h"] --> D["Makefile"]
  B --> D --> E["program.elf"] --> F["CoralNPU 执行"]
  A --> J["按 L0 开关及缓存、TCM 容量选择模型"] --> K["设置读取延迟"] --> F
  F --> G["integration：原生请求转 AXI"] --> H["公共 UCIe / MEMSIM"]
  H --> F
  F --> I["独立校验与 result 报告"]
```

平台准备见 [build.sh.md](../build.sh.md)，桥接细节见 [integration 导航](../integration/README.md)。

## 从结果找到对应源码

第一次可以只读 SMOKE 的几份文件：

1. `config.json.md`：确认输入是 41，配置控制哪些部件。
2. `smoke.cpp.md`：顺着写输入、读输入、加一、写输出、读输出看。
3. `src/Makefile.md`：确认编译的是刚读过的文件。
4. `result/README.md`：确认怎样检查输出 42。
5. `run.sh.md`：把编译、运行、校验串起来。

`smoke`、`llm` 和 `burst` 各有自己的配置和结果目录。修改 `smoke` 的 JSON 不会改变 `llm` 的输入。
根目录构建得到的 `result/build/` 只是预编译出的文件；一次完整运行会另建结果目录。

## 新建任务要准备哪些文件

| 文件 | 是否手工维护 | 用途 |
|---|---|---|
| `config.json` | 是 | 输入、平台参数、检查方式 |
| `src/Makefile` | 是 | 列出要编译的源码，接入 SDK |
| `smoke.cpp` 或自定义源码 | 是 | 实现计算和必要的输入输出处理 |
| `project_config.h` | 否 | 构建器根据 JSON 自动生成 |
| `result/某次运行/` | 否 | 每次运行的快照、产物与检查记录 |

实验配置与运行命令见[配置实验与用户负载](../../05-配置实验与USER负载详解.md)。
