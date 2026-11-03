# 共享存储集成维护

先读 README.md、INTERFACE.md 和 ../docs/layout.md。
共享装配与跨模型适配由本工程拥有；参考端、激励和跨模型测试放 tests，模型内部算法仍由 components 拥有。
不得依赖 gem5、Vortex、CoralNPU 的私有类型、处理器 ELF 或 SDK。
源码、include、组件和检查器路径只在 storage_manifest.json 维护；只验证选中目标使用的依赖。
SystemC 按宿主选择，每进程一套内核、1 fs；gem5 编译相同源码，不混用独立内核二进制。
使用真实计算、返回字节和链路证据验收；参考内存、真实内存和原生 RTL 接入分别报告。
保留原始结果与恢复路径；移动和逻辑修改分开审阅。
禁止 submodule；交付核对使用版本、提交号、文件名/大小和实际运行验收，不生成摘要清单。
