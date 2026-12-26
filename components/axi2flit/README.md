# AXI2Flit

本组件实现 AXI 与 AoU/Flit 的编解码、分帧、credit 与反压。公共帧和事务契约由 [common/interfaces](../../common/interfaces/) 拥有；UCIe 连接、存储响应端与跨组件测试由 [共享集成工程](../../integration/README.md) 拥有。目录归属见 [规则](../../docs/layout.md)。

[12 月 10 日交付的 RTL](rtl/README.md)提供独立的 `rtl-axi2flit` 和 `rtl-flit2hif` 测试。配套的 [无 gem5 联调](../../integration/tests/rtl_delivery/README.md)可接入真实 HBM4。以下说明适用于原 SystemC 组件。

## 能力与边界

- AXI 五通道，64 位字节地址、10 位 ID、16 位 USER，数据宽度 256/512/1024 位。
- 按 SIZE 对齐、不跨 4 KiB 的 INCR 突发、字节选通和窄访问；每笔最多 256 拍，并受 4 KiB 边界限制。
- 1～4 个资源平面、分类型 credit、跨帧续传和双向反压。
- 编码、解码、容量和顺序检查由模型负责；当前模型范围不包含 DRAM 调度、物理测量或运行时单端热复位。

AXI2Flit 本体连接 AXI 端口与 Flit ready/valid。`UcieAouAdapter`、`AouTarget` 和 `SimpleBurstMemory` 是集成或测试装置，分别位于 integration/src/adapters 和 integration/tests/support。真实内存由共享存储链接入，组件自测不依赖 mem_sim 或完整 UCIe 实现。

## 构建与测试

需要 C++17 编译器、make 和与编译设置匹配的 SystemC。组件目录下的入口继续保留；也可先从仓库根准备公共内核：

```bash
source common/toolchain/env.sh
export SYSTEMC_HOME=$(bash common/toolchain/systemc-prefix.sh)
export SYSTEMC_CXX_STANDARD=17
make -C components/axi2flit CXX="$CXX" preflight
```

组件回归覆盖三种位宽的功能、固定字节向量、wire、资源平面、非法请求和简化性能检查。实际计数与场景日志由 common/verif/summary.py 汇总到组件 build/verification；可用 SUMMARY_DIR 指定新目录。

跨组件协议联调另行运行：

```bash
bash integration/run.sh protocol preflight
bash integration/run.sh protocol full-link-wave
```

该路径为 AXI → AXI2Flit → UCIe → AouTarget → SimpleBurstMemory。它检查传输和参考末端，不能代替在线 mem_sim 或处理器计算验收。

## 文件与接口

| 位置 | 内容 |
|---|---|
| `systemc/include/`、`systemc/src/` | 模型接口、编解码、credit 和桥实现 |
| `../../common/interfaces/` | AoU 格式、项目 AXI 和 SimpleMem 事务契约 |
| `systemc/tb/` | 单组件激励、参考端、边界与性能测试 |
| `../../integration/src/adapters/` | 跨模型连接 |
| `../../integration/tests/protocol_link/` | 协议链路测试与波形工具 |

组件生成产物在 systemc/sim 和 build；均不提交。性能报告使用简化参考链路，不能视为完整系统持续带宽。

- [设计](docs/systemc/design.md)、[字节格式](docs/systemc/wire_contract.md)、[验证](docs/systemc/verification.md)。
- [SoC 接口](docs/SoC侧接口对接表.md)、[存储侧对接](docs/存储侧接口对接表.md)。
- [共享存储接入](../../integration/docs/全链路联合仿真接入指南.md)、[协议链路使用](../../integration/docs/UCIe全链路仿真计划与使用.md)。

负责人以仓库维护者及当前组件协作分工为准。
