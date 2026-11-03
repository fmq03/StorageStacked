# 共享存储目录调整首版

实施分支：`integrate/gmx-main`。本次没有合入 main，没有推送远程。有效目录规则见 [layout.md](../../docs/layout.md)，运行与调试入口见 [run-map.md](../../docs/run-map.md)。

## 改动范围

- 把共享存储实现、配置、清单、检查器和跨模型测试从独立 AXI 工程提取到根 integration。
- AXI 工程保留 JSON/AXI 激励、样例、运行和应用验收；两个处理器工程直接消费共享 integration。
- SystemC 提供方和项目公共契约由 common 拥有；通用结果机制与存储/平台产物策略分开。
- 可复用适配归 integration/src/adapters，参考端和 socket 激励归 tests/support，各场景拥有自己的测试。
- 校正 CMake、SCons、Make、Python、交付包装和文档引用；保留既有正式运行入口，增加共享联调入口。
- 只校验选中依赖，并恢复 HIF sanitizer 对真实内存核心的覆盖。

纯移动在 `7fe0874b`（445 文件）和 `5374bf66`（两篇文档）单独记录；构建与运行修正在 `cc2415da`。移动时核对 Git 文件内容和可执行位；323 个移动的 C++/头文件/SV 与原 HEAD 字节一致。模型算法和 RTL 逻辑未在本次改写。

## 实际验证

| 检查 | 结果与边界 |
|---|---|
| 独立 AXI | 19 项原生内存测试、在线 C ABI、八类应用场景和错误拒绝通过 |
| AXI 前后比较 | 八场景共 248 份确定性证据一致，其中 232 份字节相同，16 份仅展示路径规范化后相同；细节见 axi-comparison.json |
| 既有默认构建目录 | 原地重新配置/构建，默认 SMOKE 的真实返回与链路检查通过 |
| AXI2Flit | 58/58 项组件场景；三种位宽、固定向量、wire、边界和简化性能 |
| UCIe | 38/38 项组件回归 |
| 协议链路 | adapter、unit、配置、多位宽/RP、压力/重放和负向记分板通过；末端是参考内存 |
| Bridge RTL | 组件独立定向回归通过；RTL 本体与真实内存联调分别执行 |
| Bridge→真实内存 | 六项检查通过，77 个 Bridge 周期、600 个内存 tick |
| Bridge C++/RTL 对拍 | 相同 12 场景通过，MC 提交 1976、父错误 4，AW/W/B/AR/R 为 55/1219/55/66/1241 |
| Bridge socket | C++、RTL 两种模式分别通过实际数据检查，使用本地 mock 激励 |
| HIF | 含 SV 主机示例的 4/4 项 CTest，通过真实内存字节、mask、RMW、回压和路由检查 |
| HIF ASan/UBSan | 3/3 项通过；编译记录确认 HIF 核心、适配和真实 mem_sim 均被插桩 |
| 依赖隔离 | 无 AXI2Flit/UCIe/Bridge 时 HIF 可配置；缺选中内存明确失败；显式内存源不依赖默认源存在 |
| SystemC 选择 | 有效前缀、缺失前缀、前缀冲突、宿主 target、target/prefix 互斥五类检查通过 |
| 通用与平台 Python | manifest、结果往返/冲突、CoralNPU 五项和 Vortex 六项 runtime 测试通过 |
| CoralNPU 原生接入 | 当前宿主和共享存储重建；SMOKE 输出 42、TinyLLM 输出 blu，计算与全链路检查通过 |
| Vortex 原生接入 | x86_64 宿主和共享存储已重建；SMOKE/TinyLLM、19 项原生测试、在线 C ABI、配置和负向检查通过 |

CoralNPU 的本次运行复用了已有 native RTL 库、模型参数和程序 ELF，未重新执行 Bazel 生成 RTL。Vortex 使用已有工具与未改动的设备缓存，重新构建 gem5、存储和宿主 runtime。处理器数据验证与性能等价比较分开，本次不作跨路径的性能等价结论。

涉及 SystemC 的独立检查使用 Accellera 2.3.1/C++17，Vortex 使用自己的 gem5 内核，时间基准 1 fs。工具身份记录在 versions.json。未验证的内核/标准/平台组合不据此宣称兼容。

GCC sanitizer 首次受沙箱 ptrace/LeakSanitizer 限制，之后一次运行出现递归 DEADLYSIGNAL；失败记录完整保留。最终在沙箱外以 `ASAN_OPTIONS=handle_segv=0` 和每例 15 秒超时运行，地址与未定义行为插桩保持启用，三例通过。该结果限于所列构建和场景。

当前默认 AXI、Vortex、CoralNPU 路径继续使用 C++ AouTarget。目录调整没有启用它们的 RTL Bridge 后端，也没有连接 Bridge 与 HIF。本次未重建或验收 Docker 镜像。

## 证据与恢复

本 checkout 的原始日志、结果、逐文件移动表和恢复材料保存在 `results/layout-adjustment-20261104/`，不纳入源码提交：

- `before.json`、`working.patch`、`working-files.tar.gz` 保存原分支身份和已有工作。
- `original-moved-files.tar.gz`、`move-map.json`、`move-checks.json` 保存原文件与映射；新增两篇文档的原件也可从初始 Git HEAD 恢复。
- `pure-move-index.txt`、`pure-move-verification.json`、`source-preservation.json` 记录移动核对；`logic-index.patch` 单列引用和公共机制修改。
- baseline-axi-fresh 与 candidate-axi 保留前后结果，axi-comparison.json 记录实际比较范围。
- 大体积失败日志已无损压缩并校验；还原用 `gzip -dc <日志.gz> > <新日志路径>`，索引在 archived-failed-logs.json。

原 main stash 保留；个人 `.vscode/settings.json` 与本轮开始时一致，未纳入提交。外置 diagrams 未移回仓库。
