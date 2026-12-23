# CoralNPU 代码讲解

所属项目：CoralNPU。本组文档按源文件的职责，介绍如何构建平台、集成模块、运行用户程序和检查结果。

[返回项目文档](../README.md) · [工作区总目录](../../README.md)

## 建议阅读顺序

1. [平台构建](build.sh.md)：了解平台准备与用户编译的关系。
2. [集成层](integration/README.md)：沿着请求和响应的传递路径，了解各模块如何连接。
3. [用户任务](user/README.md)：在 [TinyLLM 配置](user/llm/config.json.md) 中选择 L0 开关与容量、ITCM 和 DTCM 容量及读取周期，按[运行脚本](user/run.sh.md)执行任务，再从[输出文件](user/llm/result/README.md)核对模型参数和内核耗时。

## 逐文件目录

| 文件 | 说明 |
|---|---|
| [build.sh.md](build.sh.md) | build.sh：第一次构建和重新构建 |
| [integration/CMakeLists.txt.md](integration/CMakeLists.txt.md) | CMakeLists.txt：仿真器怎样编译 |
| [integration/README.md](integration/README.md) | CoralNPU：存储接入代码怎么读 |
| [integration/axi_master.cc.md](integration/axi_master.cc.md) | axi_master.cc：NPU 的读写请求怎样变成 AXI 信号 |
| [integration/axi_master.hh.md](integration/axi_master.hh.md) | axi_master.hh：转换请求时要保存哪些信息 |
| [integration/config.hh.md](integration/config.hh.md) | config.hh：仿真参数从哪里来 |
| [integration/main.cc.md](integration/main.cc.md) | main.cc：仿真从哪里启动 |
| [integration/storage.cc.md](integration/storage.cc.md) | storage.cc：仿真模块怎样连接 |
| [integration/storage.hh.md](integration/storage.hh.md) | storage.hh：顶层模块有哪些部分 |
| [user/.gitignore.md](user/.gitignore.md) | .gitignore：哪些运行文件不会交给 Git 管理 |
| [user/README.md](user/README.md) | CoralNPU：用户程序怎么配置和运行 |
| [user/burst/README.md](user/burst/README.md) | burst：真实设备怎样检查多拍 AXI |
| [user/llm/config.json.md](user/llm/config.json.md) | config.json：这次运行选什么参数 |
| [user/llm/result/README.md](user/llm/result/README.md) | LLM：运行后到哪里看结果 |
| [user/llm/src/Makefile.md](user/llm/src/Makefile.md) | Makefile：用户程序怎样编译 |
| [user/llm/src/tinyllm.cpp.md](user/llm/src/tinyllm.cpp.md) | tinyllm.cpp：NPU 怎样逐个生成字符 |
| [user/llm/src/tinyllm.h.md](user/llm/src/tinyllm.h.md) | tinyllm.h：模型数据和地址怎么存 |
| [user/run.sh.md](user/run.sh.md) | run.sh：怎样编译、仿真和检查一个项目 |
| [user/smoke/config.json.md](user/smoke/config.json.md) | config.json：这次运行选什么参数 |
| [user/smoke/result/README.md](user/smoke/result/README.md) | SMOKE：运行后到哪里看结果 |
| [user/smoke/src/Makefile.md](user/smoke/src/Makefile.md) | Makefile：用户程序怎样编译 |
| [user/smoke/src/smoke.cpp.md](user/smoke/src/smoke.cpp.md) | smoke.cpp：NPU 怎样把 41 变成 42 |
