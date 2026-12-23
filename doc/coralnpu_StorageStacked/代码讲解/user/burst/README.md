# burst：真实设备怎样检查多拍 AXI

所属项目：CoralNPU。源码目录：[`coralnpu_StorageStacked/`](../../../../../coralnpu_StorageStacked/)。
源码：[user/burst](../../../../../coralnpu_StorageStacked/user/burst)。

[任务配置](../../../../../coralnpu_StorageStacked/user/burst/config.json) · [设备程序](../../../../../coralnpu_StorageStacked/user/burst/src/burst.cpp) · [Makefile](../../../../../coralnpu_StorageStacked/user/burst/src/Makefile)

burst 任务是 `program.type="custom"` 的 CoralNPU 设备程序，用于检查多拍 AXI 访问、字节掩码及边界附近的数据。程序先从 `0x90000ff0` 写入八个 32 位字，覆盖的 32 字节跨越 4 KiB 边界；再从偏移 1 开始，每隔三字节修改一个字节，并逐字回读。

邻近地址 `0x90000fec` 保存哨兵值，用于检查窄写是否影响前方数据。程序将读回数据的异或结果写至 `0x90010010` 并再次读取，最后向 mailbox `0xc0000000` 写入状态并执行 `wfi`。

`config.json` 的 `program.expect` 给出要独立核对的地址和 32 位结果，
`axi.burst_beats=4` 为默认四拍。每个原生 16 字节请求转换成四拍、每拍四字节，
AWLEN/ARLEN 为 3，末拍才置 LAST。其它合法拍数为 1、2、8、16。

比较 AXI 拆拍方式时，固定 `npu` 的时钟、L0 和 TCM 参数。默认 NPU 为 500 MHz，L0 关闭，ITCM 和 DTCM 分别为 8 和 32 KiB，两项读取延迟均为 1 个 NPU 周期。`axi.burst_beats` 决定外部总线上传输 16 字节所需的数据拍数，与片上读取周期独立设置。

在源码仓库根目录执行：

```bash
./user/run.sh burst
```

完整矩阵由
[test_burst.py](../../../../../coralnpu_StorageStacked/coralnpu/runtime/test_burst.py)
运行 1、2、4、8、16 拍，检查实际 AXI 事件中的 LEN/SIZE、两组总线 lane、
字节掩码、4 KiB 边界附近地址、反压与重放。16 拍设置在途上限 1 并开启重放。
校验器还应拒绝 LAST 提前或缺失、读数据位错误、burst 长度错误以及写拍缺失等情况。
这些检查依据实际设备、在线内存、返回数据与波形，不用配置拍数代替握手证据。
