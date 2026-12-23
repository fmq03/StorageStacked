# storage.cc：仿真模块怎样连接

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
当前源码：[本地文件或目录](../../../../coralnpu_StorageStacked/integration/storage.cc)。固定提交链接用于对照原讲解版本。

对应原文件：[coralnpu_StorageStacked/integration/storage.cc](https://github.com/hy2581/coralnpu_StorageStacked/blob/02d3644d126d96d0da52f368ff75ec61d62b4f57/integration/storage.cc)。

`storage.cc` 将 NPU 请求主端、公共存储、时钟复位和监视器连接起来。理解其生命周期时，可依次看构造函数怎样接线、复位何时释放，以及结束时怎样保存日志和波形。

## 构造函数做什么

创建 AXI 时钟、Master、AouBackend 和 AxiMonitor，并将这些组件连接到同一组 AXI 信号、时钟和复位。
创建 axi_wave.vcd，时间单位 1 fs，记录 ACLK、ARESETn、AXI 信号和后端信号。
最后注册 reset 线程。

## 各函数的输入与输出

| 函数 | 行为 |
| --- | --- |
| `Demo::reset` | 先保持复位 3.5 个 AXI 周期，再等待公共后端报告 ready，随后释放复位。 |
| `Demo::finish` | 仅执行一次。先导出后端数据，再将 Master 的接收数、完成数、最大在途数、容量拒绝数和 idle 状态交给 monitor，最后关闭 VCD。 |
| `Demo::~Demo` | 如果波形文件尚未关闭，则在析构时关闭。 |

## 为什么需要 finish

SystemC 停止推进后，监视器与后端仍需要整理在途状态和输出记录。
finish 把这些信息统一写出，使 transactions.csv、AXI 握手、flit、存储返回和波形能够相互核对。
finished 标志避免重复导出或重复关闭波形。

```mermaid
flowchart TD
  A["创建并连接组件"] --> B["复位 3.5 周期"] --> C["等待后端 ready"] --> D["释放复位并运行"]
  D --> E["finish：导出存储与 AXI 统计"] --> F["关闭 VCD"]
```

## 用默认时钟算一次复位

默认 AXI 周期为 2 ns。`3×周期 + 半周期` 等于 7 ns。
模块至少保持这段复位时间，之后还检查公共存储链路是否 ready。
若链路训练尚未完成，继续按周期等待，而不是到 7 ns 就强行开始发请求。

`bind(wires)` 将两端对应的端口连接到同一组信号。
主端写入 awvalid，存储侧就从绑定的同一信号读取它；awready 的方向相反。
信号会在两端之间实时传递，并非先复制到 trace 再重放。

## 程序结束前还要做什么

收尾时先整理已完成访问和各层记录，再关闭波形。
`accepted` 表示正式接纳多少请求，`completed` 表示交回多少响应，
`maxActive` 是运行中观察到的最大在途数，`idle` 表示是否已排空。

这些统计与 JSON 中的容量上限含义不同：容量表示最多允许多少笔请求，统计则记录实际发生的数量。
NPU 和 AXI 可以使用不同周期。reset 线程负责共同的启动条件，
具体设备步进和 AXI 握手分别由 Master 的 nativeTick 与 tick 处理。
