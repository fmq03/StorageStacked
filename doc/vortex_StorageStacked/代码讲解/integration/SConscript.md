# SConscript：gem5 构建时加入哪些文件

所属项目：Vortex。源码目录：[`vortex_StorageStacked/`](../../../../vortex_StorageStacked/)。
当前源码：[本地文件或目录](../../../../vortex_StorageStacked/integration/SConscript)。固定提交链接用于对照原讲解版本。

对应原文件：[vortex_StorageStacked/integration/SConscript](https://github.com/hy2581/vortex_StorageStacked/blob/2014e742e88dcd2d8209c4ddb86c0d6c2d0ce5c2/integration/SConscript)。

`SConscript` 将 Python 配置对象和 C++ 存储桥加入 gem5 构建流程。下文先列出输入和产物，再说明注册顺序，以及它与用户程序 Makefile 的分工。

## 输入与输出

输入为 GEM5 构建环境、STORAGE_STACK_ROOT 指向的公共项目，以及当前目录源码。
输出是链接进 gem5.opt 的 StorageBridge 对象与适配代码；本文件不产生用户 ELF。

## 代码按顺序做什么

| 语句 | 作用 |
| --- | --- |
| `Import('*')` | 使用上层 GEM5 构建环境及 Source、SimObject 等接口。 |
| `storage = ... storage_axi` | 定位公共 AXI 库的接口目录。 |
| `env.Append(CPPPATH=...)` | 加入 GEM5 SystemC、公共 AXI 和 AXI/flit 链路头文件目录。 |
| `link_options.py` | 读取本次构建的 UCIe 编译定义。 |
| `SimObject('StorageBridge.py', ...)` | 注册 StorageBridge，使 Python 配置能够创建对应 C++ 模块。 |
| `Source('axi_master.cc')` | 编译 TLM 请求转 AXI 信号的适配器。 |
| `Source('storage.cc', ...)` | 编译组件装配层，并附加 UCIe 编译参数。 |

```mermaid
flowchart LR
  A["GEM5 构建环境"] --> C["SConscript"]
  B["公共接口与链路定义"] --> C
  C --> D["StorageBridge 注册 + C++ 编译"] --> E["gem5.opt"]
```

## 与用户 Makefile 分别负责什么

用户 Makefile 编译待运行的 host 和 kernel；本文件中的 SConscript 则编译运行这些任务所需的平台组件。
如果没有注册 StorageBridge，system.py 就不能按该类型创建桥；
如果没有编译 C++ 实现，只有 Python 参数声明也无法完成访存。

`Source(...)` 把源文件交给 SCons 构建系统；
`SimObject(...)` 让 gem5 生成 Python 与 C++ 参数之间的连接代码。
这两项属于构建阶段，不会发起实际读写请求。

## 修改后怎样确认范围

改参数取值，优先改 user 的 JSON；改桥实现或注册关系，回根目录重新构建。
公共存储的源码由它自己的 SConscript 参与同一次 gem5 构建，
两边都使用 gem5 内的一套 SystemC 调度，不能用另一个独立运行器的二进制替代。
