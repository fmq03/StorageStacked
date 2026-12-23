# 项目文档总目录

本目录按项目收录使用指南、接口说明、技术报告和逐文件代码讲解。初次使用建议从[阶段二 Docker 使用说明](离线交付/README.md)开始。各项目的使用指南主要面向原生构建。

| 分类 | 内容 | 阅读入口 |
|---|---|---|
| AXI 存储 | 独立读写、AXI 接口、AXI2Flit、UCIe 和内存模型 | [使用指南](axi_StorageStacked/README.md) · [项目说明](axi_StorageStacked/项目说明.md) |
| Vortex | gem5 CPU、SimX GPU、用户程序、架构和验证 | [使用指南](vortex_StorageStacked/README.md) · [代码讲解](vortex_StorageStacked/代码讲解/README.md) |
| CoralNPU | RTL 运行平台、取指缓存容量、TCM 读取延迟与任务验证 | [使用指南](coralnpu_StorageStacked/README.md) · [代码讲解](coralnpu_StorageStacked/代码讲解/README.md) |
| 离线交付 | Docker 下载、运行、兼容处理与历史验收 | [离线使用](离线交付/README.md) · [验收说明](离线交付/VALIDATION.md) |
| 公共说明 | 编辑器与源代码导航 | [VS Code 使用](公共说明/VSCode使用说明.md) |

全部文档及其项目归属见[完整索引](文档索引.md)。

## 按阅读目的查找

- 初次运行：[AXI 最小读写](axi_StorageStacked/01-环境配置与独立负载入门.md)、[Vortex 环境配置](vortex_StorageStacked/01-用户环境配置说明.md)、[CoralNPU 环境配置](coralnpu_StorageStacked/01-用户环境配置说明.md)。
- 理解架构：[SoC 仿真分析](vortex_StorageStacked/05-研究成果一分析.md)、[AXI2Flit 设计](axi_StorageStacked/axi2flit/AXI2FLIT技术路线与设计Spec.md)、[UCIe 建模与验证](axi_StorageStacked/ucie-model/MODELING_AND_VERIFICATION.md)、[内存模型指南](axi_StorageStacked/mem_sim/文档/项目指南.md)。
- [阶段一与阶段二对比](coralnpu_StorageStacked/07-项目更新说明.md)列出 CPU、GPU 和 NPU 的参数及实测时间。[配置实验](coralnpu_StorageStacked/05-配置实验与USER负载详解.md)给出运行步骤和参数取值。
- 核对结果：[AXI 输出与验证](axi_StorageStacked/OUTPUTS.md)、[Vortex 验证](vortex_StorageStacked/07-验证说明.md)、[CoralNPU 验证](coralnpu_StorageStacked/08-验证说明.md)、[CoralNPU 结果目录](coralnpu_StorageStacked/06-result文件导读.md)。

## 路径与结果的读法

“项目根目录”指各项目的源码目录。运行命令前先进入相应目录。AXI2Flit、UCIe 和 mem_sim 的独立命令在各自的模块目录中执行。Vortex 与 CoralNPU 的 `代码讲解/` 按源文件路径组织。

旧版视频、原始日志和实验附件未随源码分发。技术报告中的历史测量仅对应当时批次。每次运行的报告和原始数据保存在任务的结果目录中。对比执行时间时，先核对任务输入、输出和实际生效的参数，再区分主机应用全程与设备内核的计时范围。
