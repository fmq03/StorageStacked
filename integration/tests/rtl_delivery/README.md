# 12 月 10 日 RTL 交付与真实内存联调

这里使用 `axi2flit_delivery_20261210.tar.gz` 的两端 RTL 和 UCIe-LLM-20261107-v1.2。下列测试均不需要 gem5。默认 JSON 应用、Vortex 和 CoralNPU 的后端选择保持原样。

## 从仓库根运行

先按[开发约定](../../../docs/development.md)准备工具链。已验证 GCC 13.4、Verilator 5.048、CMake 3.31.8、Ninja 和仓库自带 SystemC 2.3.1。使用 `BUILD_JOBS` 控制并行度。每次通过脚本运行时，结果默认放到仓库根下新的 `results/rtl-*` 目录。传入绝对路径 `RESULTS_DIR` 和 `BUILD_ROOT` 可分别指定输出和构建位置。

```bash
# 从 AXI 激励经过两端 RTL、UCIe、hif2mc 到真实内存
bash integration/run.sh rtl memsim
bash integration/run.sh rtl memsim FL_ARGS=--replay
bash integration/run.sh rtl memsim TC=2,4,16

# 使用交付包的 HIF 控制器行为模型
bash integration/run.sh rtl sv-verilator
bash integration/run.sh rtl run negative checker-negative
bash integration/run.sh rtl fl
bash integration/run.sh rtl fl RP=2 FL_ARGS='--stress --replay'

# 两端各自独立验证的入口见组件 README
bash integration/run.sh rtl help
```

| 目标 | 连接与检查 |
|---|---|
| `memsim` | AXI → axi2flit_soc → 双向 UCIe → flit2hif_target → hif2mc → HBM4 Behavioral PHY。逐拍核对 AXI 读数据、ID、响应和末拍，检查 HIF 命令与完成数、PHY 完成数以及后端排空 |
| `fl` | 相同 RTL 和 UCIe，使用交付的 `hif_mc_model.sv`。支持 `--stress` 控制器乱序注入及 `--replay` 链路注错 |
| `run`、`negative` | 双向 FIFO 直连两端，C++ 激励、AoU 消息逐字节对拍、错误注入 |
| `sv-verilator` | 双向 FIFO 直连两端，[SV 自检平台](sv_tb/README.md)的 19 个场景，无 SystemC 依赖 |
| `codec-all`、`fifo-all` | 帧编解码与 FIFO 的位宽、深度、背压测试 |

`fl` 和 `memsim` 默认执行 TC1 至 TC16。TC13 至 TC15 观察吞吐，TC16 检查未对齐 INCR 的本地 SLVERR 和链路上没有多余请求。加 `FL_ARGS=--no-perf` 跳过吞吐项，`--replay` 默认也只跑功能项。五通道握手记录在 `full_link_rtl_*.csv`。可用 `bash integration/run.sh rtl memsim FL_ARGS='--no-perf --negative-scoreboard'` 故意破坏首个预期读字节，预期程序失败并报 `R data mismatch`。

## 单独启动各组件

在仓库根目录运行。两个 RTL 单端测试都只使用本端设计和 AoU 参考对端，内存 CTest 也可脱离其它组件运行。

```bash
source common/toolchain/env.sh
make -C components/axi2flit CXX="$CXX" rtl-axi2flit
make -C components/axi2flit CXX="$CXX" rtl-flit2hif
export SYSTEMC_HOME=$(bash common/toolchain/systemc-prefix.sh)
make -C components/ucie-model/variants/rtl_delivery CXX="$CXX" validate
cmake -S components/mem_sim -B .cache/memsim-check -DCMAKE_CXX_COMPILER="$CXX" -DCMAKE_BUILD_TYPE=Debug
cmake --build .cache/memsim-check --parallel 4
ctest --test-dir .cache/memsim-check --output-on-failure
```

原有 [AXI2Flit SystemC 组件](../../../components/axi2flit/README.md)和[默认 UCIe 组件](../../../components/ucie-model/README.md)仍可分别使用 `make -C components/axi2flit preflight` 和 `make -C components/ucie-model validate`。

## 后端与时钟

- `memsim` 采用固定 AXI256、RP1、500 MHz、x8 24 GT/s PAM4 和单通道 HBM4。它以 C++20 独立构建一套 SystemC，使用 1 fs 时间分辨率。如传入 `STORAGE_SYSTEMC_PREFIX`，须提供兼容的 C++20 安装。其他 C++ 测试使用公共 SystemC 选择脚本，默认 C++17。切换内核或编译器请换构建目录。
- [测试顶层](tb/fl_rtl_top.sv)按构建选项导出 HIF 引脚。[接线代码](tb/hif_memsim.hpp)使用 `reference_64b()`，命令以 4 字节字寻址，每行 64 字节，分两次 256 位传输。组合求值后每个上升沿推进一次适配器。AXI 的 B 响应表示写数据已交给控制器，验收还要等实际内存排空。
- 真实内存容量大于本测试的 128 KiB 窗口，越界由桥的窗口参数拦截。行为模型路径还测试窗口内控制器地址错误。两者使用同一套 AXI 记分板。原 gmx 的 [Bridge](../../../components/bridge/README.md) 使用另一种 MC 接口，保留独立入口。
- **已知性能现象**。用 `bash integration/run.sh rtl memsim FL_ARGS='--perf mixed'` 复现。默认 16 拍突发持续压测时，40 μs 统计窗口内观察到读 0、写 11.872 GB/s。写流结束后所有读响应返回并通过数据核对。打印读写两个方向及零握手提示，暂未定位争用原因或调整调度策略。

## 来源与适配范围

- [9 个 RTL 文件](../../../components/axi2flit/rtl/README.md)、两份仿真模型与交付包逐字节相同。两端复用同一套 AoU 实现。交付版专用容量和链路配置位于组件的 `rtl/reference/`。其余相同的编解码、接口头和 UCIe 适配器经清单复用仓库源码。
- [配套 UCIe](../../../components/ucie-model/variants/rtl_delivery/README.md)保留交付模型、仿真入口和单元测试。默认链路继续使用主 UCIe。原包内的历史结果、LLM 基准和独立分发脚本留在原归档。
- 构建入口适配仓库工具链、目录与结果路径。针对 Verilator 5.048，纯 SV 平台关闭模块内联，测试激励在下降沿改变复位和掉链信号。所有仿真均直接编译交付 RTL。VCS 和 Verdi 流程在本次整合中未运行。

## 2026-12-27 验收记录

| 环境 | 实际检查结果 |
|---|---|
| 独立端点 | AXI2Flit 的掩码写、读、反压和本地错误响应通过。Flit2HIF 完成 64 字节掩码回读和两拍读响应 |
| 配套 UCIe | 26 项单元检查通过。无噪声和加噪分别核对 1,024 条 250 字节回显，后者双向共重放 357 次 |
| FIFO 直连 | 19 项 SV 用例通过。256 位 RP1、512 位 RP2、1024 位 RP4 三组 C++ 激励分别核对 1,475、1,395、1,370 条消息，数据错误为零 |
| UCIe + 交付控制器模型 | 256 位 RP1 功能与吞吐场景完成。RP2 压力注错 57 次 CRC 错误、178 次重放，数据错误为零 |
| UCIe + 真实 HBM4 | 功能和吞吐共 16 个场景。2,108 笔写、1,162 笔读，五通道共 58,247 次握手。PHY 完成 18,420 读和 33,722 写，与 52,142 个子请求一致。数据错误为零，TC15 吞吐问题见上文 |
| 真实 HBM4 加链路注错 | 56 次 CRC 错误、105 次重放，1,998 个子请求全部完成，数据错误为零 |
| 负向对照 | 故意翻转首个预期读字节，记分板拒绝该次运行并报 ID 250 的读数据不匹配 |

这些记录只对应表中配置。平台应用与 Docker 交付未列入本轮验收。
