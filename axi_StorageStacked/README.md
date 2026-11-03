# 独立 AXI 驱动

本工程读取 JSON 事务，由 `src/axi_storage.cc` 产生真实 AXI256 五通道握手，调用共享存储系统，再独立核对返回数据和协议证据。

共享链路由 [integration](../integration/README.md) 拥有，模型由 components 拥有。本工程保留输入、激励、运行和应用验收；Vortex 和 CoralNPU 直接使用共享 integration。目录归属见 [维护规则](../docs/layout.md)。

## 构建与运行

Linux x86-64；基础工具和可手动配置的环境要求见 [环境说明](../common/toolchain/README.md)。SystemC 默认源码在 `common/third_party/systemc`；可选择兼容的外部提供方，每进程一套内核、1 fs。

在仓库根目录执行：

```bash
./axi_StorageStacked/run.sh setup
./axi_StorageStacked/run.sh build
./axi_StorageStacked/run.sh smoke
./axi_StorageStacked/run.sh run --input axi_StorageStacked/examples/roundtrip.json
./axi_StorageStacked/run.sh test
```

`setup` 准备或检查仓库私有工具；`build` 构建共享库和本工程驱动；`smoke` 运行固定六笔读写；`run` 读取自定义 JSON；`test` 完成应用验收。smoke/run/test 使用已构建的程序，每次选择新的结果目录。

`systemc-prefix` 转交 common 的独立 SystemC 提供方；兼容入口 `link-test` 转交共享集成测试，新文档统一使用 `bash integration/run.sh protocol <目标>`。

## 输入、输出和测试

`examples/*.json` 是可运行输入，`scripts/run.py` 负责字段检查、运行编排和独立字节参考模型，`scripts/smoke.py` 定义固定小场景，`tests/test.py` 验证完整应用流程。

```json
{
  "config": {"scale": 1},
  "transactions": [
    {"command": "write", "id": 1, "address": 2415919104,
     "size": 2, "data": ["29000000"], "strobe": [15]},
    {"command": "read", "id": 1, "address": 2415919104,
     "size": 2, "beats": 1, "expected": ["29000000"]}
  ]
}
```

`size` 为每拍字节数的 log2（0～5）；data 每项按递增地址记录一拍字节；strobe 每个 bit 选择一个字节。驱动核对每笔读返回，也可用 expected 提供明确期望。输入详情见 [INPUTS](docs/INPUTS.md)。

结果保存在本工程 `results/` 或 `--output` 指定的新目录。`responses.json` 记录 ID、状态、读数据和开始/完成时间；AXI/VCD、UCIe 原始帧、内存命令/DFI 和最终镜像共同用于验收，详见 [OUTPUTS](docs/OUTPUTS.md)。成功要求 summary.json 的 passed 为 true，SMOKE 还核对专用 summary。

应用验收包括在线内存原生测试、C ABI、八类运行场景、反压、重放、DECERR、非法输入和被篡改读返回。跨组件协议测试与 RTL/HIF 联调另由 integration 管理，不包含在本应用测试的通过结论里。

## 接入和边界

外部设备使用 [共享 AXI 接口](../integration/INTERFACE.md)，CMake 链接 `StorageStacked::axi`；gem5 通过 `integration/scons/` 编译相同源码。共享源码版本和来源由 integration 记录。

驱动串行发射对齐、非独占的 INCR 子集，有效 ID 1～1023，单 burst 不跨 4 KiB。默认存储窗口、参数范围和 watchdog 见 scripts/run.py。当前仅支持启动复位；模型时序反馈不代表物理测量或 signoff。

文档导航见 [docs](docs/README.md)，验收说明见 [ACCEPTANCE](ACCEPTANCE.md)。负责人以仓库维护者及当前协作分工为准。旧外部逐文件讲解仅供历史参考。
