# 在线宿主接口

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/mem_sim/`](../../../../axi_StorageStacked/mem_sim/)。

`online.h/.cpp` 通过 C ABI 暴露 `MemorySystem`，共享库目标为 `storagestacked_memsim`。宿主负责推进时间，本接口不创建独立线程或时间循环。
AXI 项目的 `storage_axi/memsim_backend.hh/.cc` 调用该接口，并由所在进程唯一的一套 SystemC 内核调度。

宿主按以下顺序调用接口：create → 在每个原生时刻尝试 submit → step 一次 → pop 当前可容纳的响应 → finish → destroy。
`period_fs` 表示一个原生 step 对应的宿主时间长度；`clock` 表示已完成的 step 数。
通道数通过 `config::build_model` 解析，容量、密度和总线宽度保持一致。`scale` 只乘在
宿主时间映射上，不修改原生模型的速率/tCK配对。配置记录同时保留 tCK_ps、
effective_tCK_ps、period_fs 及解析出的容量参数。`memsim_stats.txt` 的内存模型内部指标
仍使用原生时间域；缩放后的端到端延迟以宿主 transactions.csv 和 period_fs 映射为准。
`scale` 用于对整段内存时间轴进行敏感度实验，不会重新选择器件速度档。宿主不得提前交付响应；响应只能在其 `completion_cycle` 对应的物理时刻到达后交付。

`submit` 返回 1 表示已复制请求、接管 ID；0 表示入口满，应保留相同请求稍后重试；
-1 表示接口错误，读取 `ss_mem_error()`。ID 在响应 pop 后可复用。
单请求不超过 transaction_bytes（当前 HBM4 为 32B），不能跨该粒度边界，ID 必须在在途请求中唯一。
写入须提供 bytes 长的数据和 0/1 byte mask；读取无需数据指针。地址为本地窗口偏移，
宿主负责窗口范围检查与拆分。`pop` 返回 0/1/-1；所有调用在同一宿主线程执行。
错误字符串有效到下一次错误为止。调用者提供有效句柄、输出目录和缓冲区。

`ss_mem_response.status` 遵循原生 ResponseStatus：0 正常、1 ECC 修正，2–7 为原生异常。
SystemC 桥把 0/1 映射为 AXI OKAY，把其余映射为 SLVERR；窗口越界在桥侧返回 DECERR，
不提交任何子请求。写完成采用原生 HostResponse 完成定义，不额外捏造固定延迟。
DFI 轨迹由实发命令重建；多拍 DFI 数据的末拍可能晚于原生写完成点，不能把该模型定义
误读为外部 RTL 的全部引脚传输结束。

当前配置使用单 stack、可配置 channel、HBM4 preset、Behavioral MemPhy 和 HostOnly 响应队列。
入口、控制器和 PHY 队列有界；训练为 8 个原生 tick。数据存于模型唯一 MemoryImage，
未访问区域按需初始化为零，无影子内存。原生刷新、行状态、调度和数据检查保持启用。
`finish` 输出原生命令、DFI、内存镜像、统计，检查业务响应排空及命令/DFI 合法性；
后台刷新无需永远停止。

桥持有有限个 burst 的数据缓冲区，按 32B 边界拆分，等待所有子请求完成后回包；
响应全局 FIFO，比同 ID 有序更严格，可能增加队头阻塞。响应 FIFO 满则保留响应，
burst 槽耗尽后停止接收新请求，背压沿 AouTarget/UCIe/AXI 返回上游。
默认不插入额外等待，response_hold 只用于压力测试。

独立 C ABI 验证：

```bash
./run.sh build
python3 mem_sim/integration/check_online.py \
  build/mem_sim/libstoragestacked_memsim.so results/api-check
```

该检查会验证掩码读写和原生完成行为，并确认队列满时可无副作用地重试，同时拒绝重复 ID 和跨粒度请求。
完整链路的 `scripts/check_memsim.py` 进一步将 AXI、原始 Flit 解码结果、子请求、
DRAM/DFI 和最终内存逐项关联。当前验收 workload 要求每个子请求均产生 RD/WR，未覆盖
控制器写合并或读转发；检查器会明确拒绝不符合该范围的结果，而不是静默略过物理证据。
