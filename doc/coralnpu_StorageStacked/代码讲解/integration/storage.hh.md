# storage.hh：顶层模块有哪些部分

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
当前源码：[本地文件或目录](../../../../coralnpu_StorageStacked/integration/storage.hh)。固定提交链接用于对照原讲解版本。

对应原文件：[coralnpu_StorageStacked/integration/storage.hh](https://github.com/hy2581/coralnpu_StorageStacked/blob/02d3644d126d96d0da52f368ff75ec61d62b4f57/integration/storage.hh)。

`storage.hh` 声明 CoralNPU 集成层的顶层模块及对外接口。先了解模块持有哪些端口、时钟和运行状态，再到 `storage.cc` 查看构造、连接和收尾过程。

## 成员分别负责什么

| 成员 | 职责 |
| --- | --- |
| `Signals wires` | 一组供发起端、接收端和监视器共用的 AXI 信号 |
| `clock / resetn` | 驱动 AXI 时序并控制复位 |
| `Master master` | 把 CoralNPU 原生请求转换为 AXI |
| `AouBackend storage` | 公共工程提供的 AXI/UCIe/MEMSIM 后端 |
| `AxiMonitor monitor` | 监测 AXI 握手并记录统计信息 |
| `wave / directory / finished` | 保存波形句柄、输出目录和收尾状态 |

## 外部接口

构造函数输入 ConfigParams；done、cycles、mailbox、doneTick 向 main.cc 提供设备状态，内部直接读取 Master。
finish 负责结束时导出与关闭记录；reset 是内部复位线程。具体实现见 [storage.cc.md](storage.cc.md)。
该类负责装配各组件；存储控制器的具体工作由公共后端完成。

```mermaid
flowchart LR
  A["main.cc"] --> B["Demo"]
  B --> C["Master"]
  C <-->|AXI wires| D["AouBackend"]
  C --> E["AxiMonitor + VCD"]
  D --> E
```

## 这个类保存了哪些东西

头文件先列出成员，实际初始化次序和行为在 [storage.cc](storage.cc.md)。
`public` 下的方法允许外部调用；`private` 下的成员由这个模块自己管理。
构造函数创建组件，析构函数在对象销毁时处理资源。

| 成员类别 | 可以怎样想象 |
|---|---|
| clock、resetn | 控制各组件的运行节拍和复位状态 |
| wires | 两端共享的信号线 |
| Master | 翻译并发送上游读写请求 |
| 公共后端 | 接收 AXI 请求，并通过链路访问在线内存 |
| monitor、波形句柄 | 记录运行期间发生的信号和事件 |
| finished | 记住是否已经收尾，避免重复关闭或重复导出 |

`finish` 用来写出最后状态；不能在请求还没完成时把它当成取消请求的快捷方式。
main.cc 通过 done/cycles/mailbox/doneTick 查询 Master 的设备状态。
这些查询没有替设备推进一个周期；推进由 SystemC 调度过程完成。
