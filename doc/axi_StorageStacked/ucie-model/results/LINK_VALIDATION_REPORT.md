# UCIe 独立链路历史验证报告

所属项目：AXI 存储。源码目录：[`axi_StorageStacked/ucie-model/`](../../../../axi_StorageStacked/ucie-model/)。

本报告由 `make validate` 于 2026-08-26 09:49:17 UTC 生成。以下结果和统计口径均为当时的数据；本次中文修订未重新执行验证。

## 1. 功能检查结果

- 单元断言：22 项通过，0 项失败。
- 系统集成断言：82 项通过，0 项失败；原始日志为 `validation_tests.log`。
- 参数扫描：36 个运行点。

## 2. 链路指标

| 场景 | 指标与结果 |
|---|---|
| 无损 24 GT/s 链路 | 利用率为 0.921253 |
| 无损往返延迟 | 平均值、P95 和 P99 均为 8.00006 ns |
| 无损误码 | SER、BER 均为 0 |
| 有噪声链路 | SER 为 4.78962e-05，BER 为 2.39481e-05，重传 506 次 |
| 反压 | FDI 884 次，重传缓存 1081 次 |
| 强制 CDR 失锁 | 失锁 10 次，最终状态为 degraded |
| deskew 异常 | 失败 153 次，最终交付 20 个 Flit |
| 48 GT/s 链路 | 原始容量为 1536 Gbps，利用率为 0.92005 |

## 3. 复现方法与结论范围

进入 `axi_StorageStacked/ucie-model/` 后执行：

```bash
make validate
```

功能指标写入 `results/tests/`。速率、lane 数、噪声、抖动和随机种子的扫描矩阵写入 `results/sweep/summary.csv`。

这些数据描述的是独立 UCIe 行为链路。要确认存储阵列的完整访问路径和真实物理通道的准确性，还需分别进行联合验证和校准。
