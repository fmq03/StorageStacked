# 独立 AXI 驱动维护

先读 README.md、docs/README.md 和 ../docs/layout.md。
本工程拥有 JSON 输入、AXI 激励、独立运行流程与应用验收；共享存储实现、清单和检查器由 ../integration 拥有。
保持 run.sh setup / build / run / smoke / test 入口。systemc-prefix 和 link-test 转交公共提供方与集成工程。
不引入处理器私有接口；不复制共享存储或模型实现。
每进程一套宿主选定的 SystemC 内核、1 fs。新运行使用新结果目录，以真实字节、计算和链路证据验收。
移动和逻辑修改分开审阅，保留原始结果和恢复路径。
禁止 submodule；交付核对使用版本、提交号、文件名/大小和实际运行验收，不生成摘要清单。
