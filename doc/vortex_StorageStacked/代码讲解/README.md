# Vortex 代码讲解

所属项目：Vortex。本组文档按源码职责介绍构建、集成、用户程序和结果检查。

[返回项目文档](../README.md) · [工作区文档总目录](../../README.md)

## 建议阅读顺序

1. [平台构建](build.sh.md)：了解平台准备与用户编译的关系。
2. [集成层](integration/README.md)：沿请求和响应理解模块连接。
3. [用户任务](user/README.md)：按配置、计算源码和运行脚本阅读。

## 逐文件目录

| 文件 | 说明 |
|---|---|
| [build.sh.md](build.sh.md) | build.sh：第一次构建和重新构建 |
| [integration/README.md](integration/README.md) | Vortex：存储接入代码怎么读 |
| [integration/SConscript.md](integration/SConscript.md) | SConscript：gem5 构建时加入哪些文件 |
| [integration/StorageBridge.py.md](integration/StorageBridge.py.md) | StorageBridge.py：Python 配置怎样传给 C++ |
| [integration/axi_master.cc.md](integration/axi_master.cc.md) | axi_master.cc：gem5 的读写请求怎样变成 AXI 信号 |
| [integration/axi_master.hh.md](integration/axi_master.hh.md) | axi_master.hh：转换请求时要保存哪些信息 |
| [integration/storage.cc.md](integration/storage.cc.md) | storage.cc：仿真模块怎样连接 |
| [integration/storage.hh.md](integration/storage.hh.md) | storage.hh：顶层模块有哪些部分 |
| [integration/system.py.md](integration/system.py.md) | system.py：gem5 怎样启动 CPU、GPU 和存储 |
| [user/.gitignore.md](user/.gitignore.md) | .gitignore：哪些运行文件不会交给 Git 管理 |
| [user/README.md](user/README.md) | Vortex：用户程序怎么配置和运行 |
| [user/llm/config.json.md](user/llm/config.json.md) | config.json：这次运行选什么参数 |
| [user/llm/result/README.md](user/llm/result/README.md) | LLM：运行后到哪里看结果 |
| [user/llm/src/Makefile.md](user/llm/src/Makefile.md) | Makefile：用户程序怎样编译 |
| [user/llm/src/host.cpp.md](user/llm/src/host.cpp.md) | host.cpp：CPU 怎样准备和检查数据 |
| [user/llm/src/kernel.cpp.md](user/llm/src/kernel.cpp.md) | kernel.cpp：GPU 怎样逐个生成字符 |
| [user/llm/src/llm_parallel.h.md](user/llm/src/llm_parallel.h.md) | llm_parallel.h：组内线程怎样共享中间结果 |
| [user/llm/src/tinyllm.h.md](user/llm/src/tinyllm.h.md) | tinyllm.h：模型数据和地址怎么存 |
| [user/run.sh.md](user/run.sh.md) | run.sh：怎样编译、仿真和检查一个项目 |
| [user/smoke/config.json.md](user/smoke/config.json.md) | config.json：这次运行选什么参数 |
| [user/smoke/result/README.md](user/smoke/result/README.md) | SMOKE：运行后到哪里看结果 |
| [user/smoke/src/Makefile.md](user/smoke/src/Makefile.md) | Makefile：用户程序怎样编译 |
| [user/smoke/src/host.cpp.md](user/smoke/src/host.cpp.md) | host.cpp：CPU 怎样准备和检查数据 |
| [user/smoke/src/kernel.cpp.md](user/smoke/src/kernel.cpp.md) | kernel.cpp：GPU 怎样把输入加一 |
