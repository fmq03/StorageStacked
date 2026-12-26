# RTL 交付包配套的 UCIe v1.2

这里使用 `axi2flit_delivery_20261210.tar.gz` 中的 [UCIe-LLM-20261107-v1.2](DELIVERY_VERSION.json)。四个模型头文件与仿真入口沿用交付源码，单元测试入口补设 1 fs 时间分辨率。模型通过双向 FDI 收发数据，使用仓库公共 AoU Format 6 头文件。独立仿真使用回显端点，默认存储链仍使用[主 UCIe 模型](../../README.md)。

在仓库根目录使用匹配的 C++17 和 SystemC 环境。

```bash
source common/toolchain/env.sh
export SYSTEMC_CXX_STANDARD=17
SYSTEMC_HOME=$(bash common/toolchain/systemc-prefix.sh)
make -C components/ucie-model/variants/rtl_delivery CXX="$CXX" SYSTEMC_HOME="$SYSTEMC_HOME" validate
```

`unit-test` 单独检查协议和 PHY。`replay-test` 分别在无噪声、加噪声两种条件下发送 1024 个 250 字节的 AoU 请求，检查顺序、ID、VC、返回字节和双向重放。两项均由 `validate` 运行。可指定 `BUILD` 和 `SUMMARY_DIR`，默认分别为 `build` 和 `$(BUILD)/validation`。汇总见 `summary.json`，原始请求、响应及指标保存在每次新建的 `roundtrip-*` 目录。
