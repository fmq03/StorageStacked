// 公开事务级 FDI 契约：UcieLink 四个数据端口统一传递 FdiFlit。
// 端口采用有界 sc_fifo 表达阻塞背压，未展开成逐信号 lp/pl 握手接口。
#pragma once

#include <systemc.h>

#include <cstddef>
#include <cstdint>
#include <ostream>
#include <vector>

// 区分业务请求与业务响应；ACK/NAK 不属于这两类，它们只存在于链路内部。
enum class BusinessKind { Request, Response };

// 链路状态：Reset 为初始 delta-cycle 值，Training 为配置的训练窗口。
// Active 表示进入业务阶段；Degraded 记录曾出现 CDR/deskew 损伤，当前为累积状态。
// Failed 表示监督器报告失败，例如 watchdog 到期；恢复传输后 Degraded 不自动清除。
enum class LinkState { Reset, Training, Active, Degraded, Failed };

// 将业务类型转换成日志中的稳定英文标识。
inline const char* to_string(BusinessKind kind) {
    return kind == BusinessKind::Request ? "request" : "response";
}

// 将状态枚举转换为 CSV/日志文本，未知值返回 unknown。
inline const char* to_string(LinkState state) {
    switch (state) {
    case LinkState::Reset: return "reset";
    case LinkState::Training: return "training";
    case LinkState::Active: return "active";
    case LinkState::Degraded: return "degraded";
    case LinkState::Failed: return "failed";
    }
    return "unknown";
}

// 提供 SystemC 调试输出需要的流插入运算符。
inline std::ostream& operator<<(std::ostream& os, LinkState state) {
    return os << to_string(state);
}

// payload 按当前格式的固定容量补零；valid_bytes 记录调用方真正提供的数据长度。
// Payload 会进入线上 Frame.bytes；ID、VC、类型、时间戳是旁路仿真元数据，
// 不经过 PHY 损伤。VC 当前用于传递和核对，未实现独立虚通道调度或队列。
struct FdiFlit {
    // 固定容量的业务字节数组，以及其中实际有效的字节数。
    std::vector<std::uint8_t> payload;
    std::size_t valid_bytes = 0;
    // 业务标识与属性；transaction_id 不等于 Adapter 分配的链路序号。
    std::uint64_t transaction_id = 0;
    std::uint8_t vc = 0;
    BusinessKind kind = BusinessKind::Request;
    // transaction_start 保留请求的起始时间；fdi_time 为本次方向的注入时间。
    sc_core::sc_time transaction_start;
    sc_core::sc_time fdi_time;
};

// 输出事务摘要，不展开 Payload，便于 FIFO 和模块调试。
inline std::ostream& operator<<(std::ostream& os, const FdiFlit& flit) {
    return os << "FdiFlit{id=" << flit.transaction_id << ",vc="
              << static_cast<unsigned>(flit.vc) << ",kind=" << to_string(flit.kind)
              << ",bytes=" << flit.valid_bytes << "}";
}
