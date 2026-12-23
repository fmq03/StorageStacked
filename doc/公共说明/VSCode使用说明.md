# VS Code 使用

所属项目：公共说明。源码目录：[`.vscode/`](../../.vscode/)。

在本机或通过 Remote-SSH 打开 `zhongxing.code-workspace` 或整个 `StorageStacked/` 目录，即可加载总工作区配置。Vortex 和 CoralNPU 也各自提供编辑器配置，可单独打开。
本文先介绍各语言的索引方式，再说明如何刷新和验证。若当前打开的是上一级目录，请改为打开本工作区文件，以确保项目设置生效。

历史编辑器测试主要覆盖两个平台的 `user/` 和 `integration/`：包括 20 个 C/C++ 源文件及头文件、gem5 集成 Python 脚本和用户运行 Shell 脚本。此外，还检查 CoralNPU 原生设备库源码的前端解析，以及 wrapper 类型定义的跳转；这些检查不代表覆盖了全部 third_party 源码。

F12 / Ctrl+单击跳到定义，Alt+F12 查看定义，Alt+← 返回。推荐扩展记录在 [extensions.json](../../.vscode/extensions.json)。使用 Remote-SSH 时，请在远程端安装所需扩展。

只用集成终端运行 [Docker 示例](../离线交付/README.md) 时可跳过下文。代码索引需要另行准备原生构建环境。历史依赖检查和本地数据库未随仓库提供。准备好 Python 3、npm 和网络后，可在根目录执行 `bash .vscode/setup_verification.sh` 安装项目使用的 clangd 及检查工具。

## C/C++ 配置

各用户程序分别提取实际构建命令，并将各自的生成头文件保存在 `.vscode/projects/<平台>/<程序>/sources`。Vortex 主机和设备使用各自的架构参数，CoralNPU 用户程序使用 RISC-V 参数。源码头文件优先指向原始 `user` 目录。只有生成的 `project_config.h` 指向对应程序的专用快照。本范围内不使用相邻源文件的猜测参数代替实际构建命令。

两个平台都有 `storage_axi::Master` 等同名但实现不同的类型。无论打开总工作区还是单独打开子项目，`clangd_router.py` 都会将集成代码和各个独立用户程序分配给不同的 clangd 进程，并使用独立的编译数据库，避免跨平台串跳，也避免 smoke 中的 `main`、`kernel_main` 等跳转到 llm。各程序目录中的 `.clangd` 指定对应的编译数据库；路由层只转发语言服务器的实际响应。

CoralNPU 原生库索引按当前 L0/TCM 变体提取。提取时会移除 clangd 不接受的 GCC 路径选项，并保留实际构建使用的头文件搜索路径。Bazel 外部依赖指向其持久目录，避免后续编译用户程序时清理 execroot 链接，导致 Abseil 等头文件失联。

clangd 固定使用 22.1.0，安装在 `.vscode/tools/`。该版本修复了 RVV intrinsic 预编译头问题。CoralNPU 的向量头文件使用此版本提供的头文件，普通标准库头文件仍使用实际工具链的头文件；没有通过虚构函数声明或改变硬件 ISA 来消除报错。上游问题与修复：[LLVM #109634](https://github.com/llvm/llvm-project/issues/109634)、[LLVM #171981](https://github.com/llvm/llvm-project/pull/171981)。

## 刷新与验证

修改 `user/*/config.json`、生成头或构建参数后，在总工作区根目录运行：

```bash
bash .vscode/refresh_user_navigation.sh
python3 .vscode/verify_user_navigation.py
```

刷新时会准备固定版本的验证工具、编译各用户程序，并提取每个程序的实际编译命令；同时根据当前 NPU L0/TCM 配置刷新原生库编译动作和 Chisel 标签。刷新不会重新运行平台仿真。生成文件保存在 `.vscode/`，不会写入用户结果目录。对应任务为“索引：刷新 user 和 integration”和“索引：逐文件验证 user 和 integration 跳转”。刷新后执行 `clangd: Restart language server`；首次应用新路径时执行 `Developer: Reload Window`。

验证会逐个解析全部 20 个 C/C++ 文件，再通过真实 LSP 定义请求检查项目声明、调用、成员、变量和宏，排查跳转到其他平台、其他用户程序或源码快照的错误；同时检查总工作区和单独打开子项目两种方式。结果保存在 `.vscode/user_navigation_verification.json`；总览位于 `summary`，每个请求都保留源文件、行号和实际目标。该检查不会自动操作 VS Code 窗口。

Python 代码由 Pylance 负责索引。每个子项目的 `pyrightconfig.json` 隔离同名运行时模块；gem5 的动态导入通过仅供编辑器使用的映射指向实际源码。验证包括 CoralNPU 的 `result_layout`、`rtl_build`、配置和会话模块，并检查它们在总工作区及单独打开 CoralNPU 时是否都跳转到自身源码。SCons 注入的 `Source`、`SimObject` 等构建全局名称，以及配置中的普通字符串，不属于源码中的静态函数引用。

Shell 函数和变量的跳转由 Bash IDE 提供。构建、结果和缓存目录不参与自动扫描。源码中的 RVV intrinsic 由编译器内建生成，没有普通 C++ 函数体可供跳转；已通过完整前端解析检查其类型和调用。

## 其他已有入口

运行 `bash .vscode/refresh_navigation.sh` 还会刷新 AXI、第三方构建元数据、gem5 Python 映射及 Chisel 标签，可能需要等待构建锁。`verify_navigation.py` 和 `verify_hdl_navigation.cjs` 保留为依赖库及 RTL 的补充检查，不替代上述 user/integration 验证。

Verilog/SystemVerilog 使用 SystemVerilog 扩展；Scala/Chisel 使用 ctagsx 建立名称索引。补充验证包含对 `SCore → UncachedFetch → FetchL0Cache` 的真实定义提供器查询，结果记录在 `hdl_navigation_verification.json`；这不等同于对整个 RTL 进行类型检查或综合验证。

用户结果已按 config/logs/build/traces/checks/views 分类。编辑器生成头文件和数据库使用 `.vscode/projects/` 下的独立快照，不依赖任何历史 result 目录；修改配置或生成 RTL 后，仍需执行上述刷新。新增文档入口为 [result 文件导读](../coralnpu_StorageStacked/06-result文件导读.md) 和 [项目更新说明](../coralnpu_StorageStacked/07-项目更新说明.md)。
