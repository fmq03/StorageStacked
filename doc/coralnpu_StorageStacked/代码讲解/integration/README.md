# CoralNPU：存储接入代码怎么读

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../coralnpu_StorageStacked/)。
源码：[integration](../../../../coralnpu_StorageStacked/integration)。

本组文档解释 CoralNPU 的集成代码如何把计算请求送入公共存储，再将响应交回计算端。建议按“仿真入口、模块连接、请求转换”的顺序阅读；头文件说明接口与状态，实现文件说明具体行为。

CoralNPU 在独立的 SystemC 进程中运行。核心经取指 L0 和 ITCM 获取指令，通过 DTCM 访问片上数据。外部读写经 AXI 主端进入公共存储链路。

## 按文件找说明

| 文件 | 作用 |
| --- | --- |
| [CMakeLists.txt.md](CMakeLists.txt.md) | 将原生运行库、桥接代码与公共存储链接为 coralnpu_sim |
| [config.hh.md](config.hh.md) | 说明 NPU 时钟、两项 TCM 读延迟及 AXI 主端配置 |
| [main.cc.md](main.cc.md) | 核对 L0 开关和容量、两块 TCM 的容量，启动独立的 SystemC 仿真 |
| [storage.hh.md](storage.hh.md) | 声明顶层桥接组件与接口 |
| [storage.cc.md](storage.cc.md) | 连接各模块，并处理复位、监控及结束时的数据导出 |
| [axi_master.hh.md](axi_master.hh.md) | 声明请求状态、在途队列及信号驱动接口 |
| [axi_master.cc.md](axi_master.cc.md) | 设置 TCM 读延迟，装载设备程序，将外部请求转换为 AXI 事务并返回响应 |

## 输入和结果

输入：resolved.json、NPU 用户 ELF、原生设备发出的 16 字节请求。
输出：AXI 五通道信号、回送 NPU 的真实返回数据，以及完成记录、CSV 和波形。
公共存储接收 AXI，继续完成 UCIe 传输与 MEMSIM 访问。

```mermaid
flowchart LR
  A["main.cc / 配置"] --> B["storage.cc / 装配"]
  C["CoralNPU 原生请求"] <--> D["axi_master"] <--> E["公共 AXI 存储"]
  B --> D
  B --> E
```

用户负载见 [user 导航](../user/README.md)，平台构建见 [build.sh.md](../build.sh.md)。

## 先弄清这四件事

| 问题 | 本目录中的位置 |
|---|---|
| 程序从哪里开始运行？ | `main.cc` 中的 `sc_main` 负责启动独立的 SystemC 仿真 |
| 谁把时钟、信号和模块连起来？ | `storage.cc` |
| 请求尚未完成时保存在哪里？ | `axi_master.hh` 中的 Txn、active 和队列 |
| 真实返回怎样送回设备？ | `axi_master.cc` 的完成处理 |

“主端”发起读写请求；“存储侧”接收请求并返回数据或状态。
一组 `Signals` 保存两端共享的信号值。两端绑定到这组信号后，就接入了同一组连线。
监测器观察这组导线，记录握手，不代替设备计算或提供读数据。

设备侧以 16 字节块发出原生请求，适配器保留设备 ID 和序号，
再为传输分配 AXI ID。两类编号服务于不同接口，响应要准确关联回原设备请求。

## 怎样定位一次具体读写

先区分片上与外部访问。核对片上模型配置时查看 `config/npu_model.json`。跟踪外部读写时，在 `traces/npu_requests.csv` 找到地址、方向、ID 与时间，再看 AXI 的地址握手和 B/R 返回。
不要一开始就阅读整份大 VCD。先用 CSV 找到目标时间段，再放大波形。
如果不熟悉 `VALID/READY`，先看 [AXI 输入说明](../../../axi_StorageStacked/INPUTS.md) 中的五类信号和接收条件。
