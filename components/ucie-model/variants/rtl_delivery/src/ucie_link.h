// 可复用的双向 UCIe SystemC 行为链路，公开边界仅包含 FDI 事务与链路状态。
// 单方向数据通路：TxAdapter -> PhyChannel -> RxAdapter。
// 单方向可靠性闭环：RxAdapter -> FeedbackPath -> TxAdapter，正反向分别独立。
#pragma once

#include <systemc.h>

#include <algorithm>
#include <cstdint>
#include <deque>
#include <map>
#include <string>
#include <utility>
#include <vector>

#include "ucie_common.h"
#include "ucie_fdi.h"
#include "ucie_phy.h"

// 内部类型与模块，不作为外部业务端点的接口。
namespace ucie_detail {

// AoU 端点传递完整 PLP，包括纯 credit 帧；不可把短包补零伪装成完整协议内容。
inline void require_valid_fdi(const Config& cfg, const FdiFlit& flit) {
    if (flit.payload.size() != cfg.payload_bytes())
        throw std::runtime_error("FDI payload is not padded to configured size");
    if (flit.valid_bytes > flit.payload.size())
        throw std::runtime_error("FDI valid_bytes exceeds payload");
    if (cfg.flit_format == FlitFormat::AouFormat6 && flit.valid_bytes != 250U)
        throw std::runtime_error("AoU FDI valid_bytes must be exactly 250");
}

// 内部链路帧，不跨越 UcieLink 的公开 FDI 端口。
// 仅 bytes 经 PHY 损伤；其余字段为旁路元数据，用于重传关联和统计。
struct Frame {
    // 完整 Flit 字节含帧头与 CRC；内部 seq 保留完整序号，线上只编码低 8 位。
    std::vector<std::uint8_t> bytes;
    std::uint64_t seq = 0;
    // 从输入 FdiFlit 继承业务属性和原始时间戳，重传时不重置业务起点。
    std::uint64_t transaction_id = 0;
    std::uint8_t vc = 0;
    std::size_t valid_bytes = 0;
    BusinessKind kind = BusinessKind::Request;
    bool replay = false;
    sc_core::sc_time transaction_start;
    sc_core::sc_time fdi_time;
};

// 输出内部帧的链路序号与业务 ID，供 FIFO 调试使用。
inline std::ostream& operator<<(std::ostream& os, const Frame& frame) {
    return os << "Frame{seq=" << frame.seq << ",id=" << frame.transaction_id << "}";
}

// 可靠性反馈：ACK 表示累计确认到 seq；NAK 表示希望从 seq 开始重传。
// seq 是内部完整序号，反馈路径当前不进行字节编码或误码注入。
struct FbMsg {
    bool is_nak = false;
    std::uint64_t seq = 0;
};

// 将反馈格式化为 ACK{序号} 或 NAK{序号}。
inline std::ostream& operator<<(std::ostream& os, const FbMsg& msg) {
    return os << (msg.is_nak ? "NAK{" : "ACK{") << msg.seq << "}";
}

// 去除链路帧头、CRC 等字段，取出固定容量 Payload 并恢复公开事务。
// 调用前由 RxAdapter 完成 CRC 和顺序检查；本函数不重复校验 CRC。
inline FdiFlit unpack_fdi(const Config& cfg, const Frame& frame) {
    if (frame.bytes.size() < 2U + cfg.payload_bytes()) {
        throw std::runtime_error("received frame is shorter than the configured FDI payload");
    }
    FdiFlit flit;
    if (cfg.flit_format == FlitFormat::AouFormat6) {
        if (frame.bytes.size() != 256U)
            throw std::runtime_error("AoU physical flit must be exactly 256B");
        aou_format6::Frame physical{};
        std::copy(frame.bytes.begin(), frame.bytes.end(), physical.begin());
        const auto plp = aou_format6::gather(physical);
        flit.payload.assign(plp.begin(), plp.end());
    } else {
        flit.payload.assign(frame.bytes.begin() + 2U,
                            frame.bytes.begin() + 2U + cfg.payload_bytes());
    }
    flit.valid_bytes = frame.valid_bytes;
    flit.transaction_id = frame.transaction_id;
    flit.vc = frame.vc;
    flit.kind = frame.kind;
    flit.transaction_start = frame.transaction_start;
    flit.fdi_time = frame.fdi_time;
    return flit;
}

// 发送适配器：接收业务事务，分配序号，缓存未确认帧，并执行 Go-Back-N 重传。
SC_MODULE(TxAdapter) {
    // 业务输入、完整帧输出、该方向的 ACK/NAK 输入。
    sc_core::sc_fifo_in<FdiFlit> fdi_in;
    sc_core::sc_fifo_out<Frame> phy_out;
    sc_core::sc_fifo_in<FbMsg> fb_in;

    // 状态变量用于描述反馈处理阶段；真正的重传范围由游标与缓存维护。
    enum class TxState { Idle, AckReceived, NakReceived, NakInProgress };

    SC_HAS_PROCESS(TxAdapter);
    // sender 与 feedback 为两个协作进程：发送等待期间仍可接收 ACK/NAK。
    TxAdapter(sc_core::sc_module_name name, const Config& cfg, LinkStats* stats,
              sc_core::sc_time ui, std::string direction)
        : sc_module(name), cfg_(cfg), stats_(stats), ui_(ui), direction_(std::move(direction)) {
        // 当前软件模型采用派生的超时阈值，额外留出 64 UI 余量，无独立 CLI 开关。
        replay_timeout_ui_ = 4U * (cfg_.serialize_ui() + cfg_.tx_pipe_ui + cfg_.channel_ui +
                                   cfg_.rx_pipe_ui + cfg_.feedback_ui + 64U);
        SC_THREAD(sender);
        SC_THREAD(feedback);
    }

    // 训练结束后调度发送：优先处理重传，再接收新事务；两者共享串行化带宽。
    void sender() {
        wait(static_cast<double>(cfg_.train_ui) * ui_);
        for (;;) {
            bool sent = false;
            if (replay_active_) {
                // ACK 可在等待期间移除缓存条目，因此每次按当前游标重新查找。
                auto it = retry_buffer_.lower_bound(replay_cursor_);
                if (it == retry_buffer_.end() || it->first > replay_end_) {
                    replay_active_ = false;
                    tx_state_ = TxState::Idle;
                } else {
                    // send_one 中的 wait 可让 ACK 线程擦除 it；等待前保存序号。
                    const std::uint64_t replay_seq = it->first;
                    send_one(replay_seq, it->second, true);
                    replay_cursor_ = replay_seq + 1U;
                    if (replay_cursor_ > replay_end_) {
                        replay_active_ = false;
                        tx_state_ = TxState::Idle;
                    }
                    sent = true;
                }
            }

            if (!sent) {
                // 未确认窗口有空位才读取 FDI；满时不取数据，背压逐级返回请求源。
                if (fdi_in->num_available() > 0 &&
                    retry_buffer_.size() < cfg_.retry_buffer_size) {
                    FdiFlit flit = fdi_in->read();
                    require_valid_fdi(cfg_, flit);
                    // 先将事务存入重传缓存，再发送；缓存保存原始 Payload 和时间戳。
                    const std::uint64_t seq = next_seq_++;
                    retry_buffer_[seq] = Entry{std::move(flit)};
                    stats_->max_retry_buffer_occupancy = std::max<std::uint64_t>(
                        stats_->max_retry_buffer_occupancy, retry_buffer_.size());
                    send_one(seq, retry_buffer_.at(seq), false);
                    sent = true;
                } else if (fdi_in->num_available() > 0) {
                    ++stats_->retry_buffer_full_events;
                }
            }

            if (!sent) {
                if (!retry_buffer_.empty()) {
                    // 等反馈或新输入，也允许超时唤醒；长期无进展时重传剩余窗口。
                    wait(static_cast<double>(replay_timeout_ui_) * ui_,
                         wake_ev_ | fdi_in->data_written_event());
                    const sc_core::sc_time since = sc_core::sc_time_stamp() - last_progress_;
                    if (!replay_active_ && !retry_buffer_.empty() &&
                        since >= static_cast<double>(replay_timeout_ui_) * ui_) {
                        replay_active_ = true;
                        replay_cursor_ = retry_buffer_.begin()->first;
                        replay_end_ = retry_buffer_.rbegin()->first;
                        tx_state_ = TxState::NakInProgress;
                        ++stats_->replay_timeout_events;
                    }
                } else {
                    wait(wake_ev_ | fdi_in->data_written_event());
                }
            }
        }
    }

    // 独立接收反馈：累计 ACK 释放缓存，NAK 指定 Go-Back-N 重传起点。
    void feedback() {
        for (;;) {
            const FbMsg fb = fb_in->read();
            last_progress_ = sc_core::sc_time_stamp();
            if (!fb.is_nak) {
                ++stats_->ack_count;
                tx_state_ = TxState::AckReceived;
                // 累计确认：所有不大于 ACK 序号的事务都可从缓存移除。
                auto it = retry_buffer_.begin();
                while (it != retry_buffer_.end() && it->first <= fb.seq) {
                    it = retry_buffer_.erase(it);
                }
                if (!replay_active_) tx_state_ = TxState::Idle;
            } else {
                ++stats_->nak_count;
                tx_state_ = TxState::NakReceived;
                // 找到首个仍保留且不早于 NAK 的帧；找不到则记录为过期 NAK。
                auto it = retry_buffer_.lower_bound(fb.seq);
                if (it == retry_buffer_.end()) {
                    ++stats_->stale_nak_count;
                    if (!replay_active_) tx_state_ = TxState::Idle;
                } else {
                    replay_active_ = true;
                    replay_cursor_ = it->first;
                    replay_end_ = retry_buffer_.rbegin()->first;
                    tx_state_ = TxState::NakInProgress;
                }
            }
            // 在下一个 delta-cycle 唤醒发送进程，避免为反馈额外增加物理时间。
            wake_ev_.notify(sc_core::SC_ZERO_TIME);
        }
    }

private:
    // 缓存原始事务；每次重传重新封装帧头和 CRC，以纳入 replay 标志变化。
    struct Entry { FdiFlit flit; };

    // 发送一帧：构造内部 Frame，等待整帧串行化 UI，再交给 PHY。
    // 在 wait 前复制缓存内容，后续反馈删除缓存条目不影响已构造的 Frame。
    void send_one(std::uint64_t seq, const Entry& entry, bool replay) {
        Frame frame;
        frame.seq = seq;
        frame.transaction_id = entry.flit.transaction_id;
        frame.vc = entry.flit.vc;
        frame.valid_bytes = entry.flit.valid_bytes;
        frame.kind = entry.flit.kind;
        frame.replay = replay;
        frame.transaction_start = entry.flit.transaction_start;
        frame.fdi_time = entry.flit.fdi_time;
        frame.bytes = build_flit(cfg_, seq, entry.flit.payload, replay);
        stats_->tx_busy_since_tick = sc_core::sc_time_stamp().value();
        stats_->tx_serializing = true;
        wait(static_cast<double>(cfg_.serialize_ui()) * ui_);
        stats_->tx_serialized_ticks +=
            sc_core::sc_time_stamp().value() - stats_->tx_busy_since_tick;
        stats_->tx_serializing = false;
        phy_out->write(frame);
        last_progress_ = sc_core::sc_time_stamp();
        if (replay) ++stats_->tx_replay_flits; else ++stats_->tx_new_flits;
    }

    const Config& cfg_;
    LinkStats* stats_;
    sc_core::sc_time ui_;
    std::string direction_;
    std::uint32_t replay_timeout_ui_ = 0;
    TxState tx_state_ = TxState::Idle;
    std::uint64_t next_seq_ = 0;
    // 以完整单调序号排序的未确认窗口；线上 8 位回绕不改变内部 map 的顺序。
    std::map<std::uint64_t, Entry> retry_buffer_;
    bool replay_active_ = false;
    // 当前重传闭区间 [replay_cursor_, replay_end_]，可能被后续 NAK 更新。
    std::uint64_t replay_cursor_ = 0;
    std::uint64_t replay_end_ = 0;
    // 最近发送或收到反馈的时刻，用于判断是否长期无进展。
    sc_core::sc_time last_progress_;
    sc_core::sc_event wake_ev_;
};

// SystemC 时间包装层：调用纯 C++ PHY，累计误码统计，并安排帧到达时刻。
// ingress/egress 分离支持流水线在途帧，不会让每帧传播延迟串行占用整个通道。
SC_MODULE(PhyChannel) {
    sc_core::sc_fifo_in<Frame> in;
    sc_core::sc_fifo_out<Frame> out;

    SC_HAS_PROCESS(PhyChannel);
    // 每个通道独立持有 BehavioralPhy，因此随机流与 CDR 状态互不共享。
    PhyChannel(sc_core::sc_module_name name, const Config& cfg, LinkStats* stats,
               sc_core::sc_time ui)
        : sc_module(name), cfg_(cfg), stats_(stats), ui_(ui), phy_(cfg) {
        SC_THREAD(ingress);
        SC_THREAD(egress);
    }

    // 输入进程：立即计算本帧损伤，随后登记其未来可交付时间。
    void ingress() {
        for (;;) {
            Frame frame = in->read();
            const double now_ui = sc_core::sc_time_stamp() / ui_;
            PhyResult result = phy_.transmit(frame.bytes, now_ui);
            ++stats_->total_phy_frames;
            stats_->total_symbols += result.total_symbols;
            stats_->symbol_errors += result.symbol_errors;
            stats_->total_bits += static_cast<std::uint64_t>(frame.bytes.size()) * 8U;
            stats_->bit_errors += result.bit_errors;
            if (result.deskew_failure) ++stats_->deskew_failures;
            if (result.extra_error) ++stats_->extra_error_flits;
            // 当前模型在 PHY 处理时刻更新 CDR 抽象，而非逐符号跟踪时钟相位。
            phy_.observe(now_ui, result);
            stats_->cdr_lock_loss_count = phy_.lock_loss_count();

            frame.bytes = std::move(result.rx_bytes);
            // 串行化已由 TxAdapter 等待；此处只增加流水线、传播与最大偏斜。
            const std::uint32_t pipe_ui = cfg_.tx_pipe_ui + cfg_.channel_ui +
                                          result.max_skew_ui + cfg_.rx_pipe_ui;
            pending_.push_back({std::move(frame), sc_core::sc_time_stamp() +
                                                     static_cast<double>(pipe_ui) * ui_});
            arrived_.notify(sc_core::SC_ZERO_TIME);
        }
    }

    // 输出进程：按输入顺序等待到期；下游 FIFO 满时 write 会继续阻塞。
    void egress() {
        for (;;) {
            if (pending_.empty()) {
                wait(arrived_);
                continue;
            }
            auto item = std::move(pending_.front());
            pending_.pop_front();
            const sc_core::sc_time now = sc_core::sc_time_stamp();
            if (item.second > now) wait(item.second - now);
            out->write(item.first);
        }
    }

private:
    const Config& cfg_;
    LinkStats* stats_;
    sc_core::sc_time ui_;
    BehavioralPhy phy_;
    std::deque<std::pair<Frame, sc_core::sc_time>> pending_;
    sc_core::sc_event arrived_;
};

// 接收适配器：CRC 检查、模 256 序号判断、重复帧丢弃和可靠性反馈。
SC_MODULE(RxAdapter) {
    sc_core::sc_fifo_in<Frame> phy_in;
    sc_core::sc_fifo_out<FbMsg> fb_out;
    sc_core::sc_fifo_out<FdiFlit> fdi_out;

    enum class RxState { NoRetry, RetryInProgress };

    SC_HAS_PROCESS(RxAdapter);
    // 注册一个接收进程；seq 的解释受 Config 中小于半窗口的缓存约束保护。
    RxAdapter(sc_core::sc_module_name name, const Config& cfg, LinkStats* stats,
              std::string direction)
        : sc_module(name), cfg_(cfg), stats_(stats), direction_(std::move(direction)) {
        SC_THREAD(run);
    }

    // 接收与交付循环：只有 CRC 正确且序号等于期望值的帧才交给业务端点。
    void run() {
        for (;;) {
            Frame frame = phy_in->read();
            const FlitCheck check = check_flit(cfg_, frame.bytes);
            const std::uint8_t expected8 = static_cast<std::uint8_t>(expected_seq_ & 0xFFU);
            // 模 256 差值：0 为期望帧，1..127 为超前帧，128..255 视为旧帧。
            const std::uint8_t diff =
                static_cast<std::uint8_t>((check.seq8 - expected8) & 0xFFU);

            if (check.crc_ok && diff == 0U) {
                rx_state_ = RxState::NoRetry;
                frames_since_nak_ = 0;
                // 先完成业务交付，再发 ACK；接收端背压也会延迟确认返回。
                fdi_out->write(unpack_fdi(cfg_, frame));
                fb_out->write(FbMsg{false, expected_seq_});
                ++expected_seq_;
            } else if (check.crc_ok && diff > 127U) {
                // 旧帧已经交付过，不重复输出；重发最近的累计 ACK 帮助发送端前进。
                ++stats_->duplicate_drop_count;
                if (expected_seq_ > 0U) fb_out->write(FbMsg{false, expected_seq_ - 1U});
            } else {
                if (!check.crc_ok) ++stats_->crc_fail_count;
                else ++stats_->seq_fail_count;
                // 首次错误立即 NAK，后续按帧数抑制重复 NAK，避免过量反馈。
                const bool send_nak = (rx_state_ == RxState::NoRetry) ||
                                      (++frames_since_nak_ >= cfg_.nak_repeat_frames);
                if (send_nak) {
                    fb_out->write(FbMsg{true, expected_seq_});
                    frames_since_nak_ = 0;
                }
                rx_state_ = RxState::RetryInProgress;
            }
        }
    }

private:
    const Config& cfg_;
    LinkStats* stats_;
    std::string direction_;
    RxState rx_state_ = RxState::NoRetry;
    // 完整期望序号单调递增；比较线上帧头时只使用其低 8 位。
    std::uint64_t expected_seq_ = 0;
    std::uint32_t frames_since_nak_ = 0;
};

// 理想反馈通道：ACK/NAK 具有固定延迟，可流水化，不施加误码或主带带宽竞争。
// 它是链路内部确认路径，与反向业务响应通道是不同对象。
SC_MODULE(FeedbackPath) {
    sc_core::sc_fifo_in<FbMsg> in;
    sc_core::sc_fifo_out<FbMsg> out;

    SC_HAS_PROCESS(FeedbackPath);
    // 分离接收与发送进程，使多个反馈可同时处于传播途中。
    FeedbackPath(sc_core::sc_module_name name, const Config& cfg, sc_core::sc_time ui)
        : sc_module(name), cfg_(cfg), ui_(ui) {
        SC_THREAD(ingress);
        SC_THREAD(egress);
    }

    // 为反馈登记当前时刻 + feedback_ui 的到期时间。
    void ingress() {
        for (;;) {
            const FbMsg msg = in->read();
            pending_.push_back({msg, sc_core::sc_time_stamp() +
                                     static_cast<double>(cfg_.feedback_ui) * ui_});
            arrived_.notify(sc_core::SC_ZERO_TIME);
        }
    }

    // 按登记顺序返回到期反馈；有界输出 FIFO 仍可能造成阻塞。
    void egress() {
        for (;;) {
            if (pending_.empty()) {
                wait(arrived_);
                continue;
            }
            const auto item = pending_.front();
            pending_.pop_front();
            const sc_core::sc_time now = sc_core::sc_time_stamp();
            if (item.second > now) wait(item.second - now);
            out->write(item.first);
        }
    }

private:
    const Config& cfg_;
    sc_core::sc_time ui_;
    std::deque<std::pair<FbMsg, sc_core::sc_time>> pending_;
    sc_core::sc_event arrived_;
};

}  // 链路内部实现命名空间结束。

// 可复用公开边界：soc_tx_in -> 正向链路 -> mem_rx_out；
//                 mem_tx_in -> 反向链路 -> soc_rx_out。
// 两组数据通路与 ACK/NAK 通路互相独立；有界 FIFO 提供事务级阻塞背压。
SC_MODULE(UcieLink) {
    // 计算侧发请求/收响应，存储侧发响应/收请求，端口方向以本模块为参照。
    sc_core::sc_fifo_in<FdiFlit> soc_tx_in;
    sc_core::sc_fifo_out<FdiFlit> soc_rx_out;
    sc_core::sc_fifo_in<FdiFlit> mem_tx_in;
    sc_core::sc_fifo_out<FdiFlit> mem_rx_out;
    // 将 LinkState 编码成 unsigned，便于使用标准 SystemC 信号跟踪。
    sc_core::sc_out<unsigned> link_state;

    SC_HAS_PROCESS(UcieLink);
    // 构造并连接两个方向；反向配置复制正向参数，仅派生不同随机种子。
    // 内部数据 FIFO 深度固定为 4，反馈 FIFO 深度固定为 64。
    UcieLink(sc_core::sc_module_name name, const Config& cfg, Stats* stats,
             sc_core::sc_time ui)
        : sc_module(name), cfg_(cfg), reverse_cfg_([&cfg] {
              Config reverse = cfg;
              reverse.seed ^= 0xA5A55A5AU;
              return reverse;
          }()), stats_(stats), ui_(ui),
          fwd_tx_to_phy_("fwd_tx_to_phy", 4), fwd_phy_to_rx_("fwd_phy_to_rx", 4),
          fwd_rx_to_feedback_("fwd_rx_to_feedback", 64),
          fwd_feedback_to_tx_("fwd_feedback_to_tx", 64),
          rev_tx_to_phy_("rev_tx_to_phy", 4), rev_phy_to_rx_("rev_phy_to_rx", 4),
          rev_rx_to_feedback_("rev_rx_to_feedback", 64),
          rev_feedback_to_tx_("rev_feedback_to_tx", 64),
          fwd_tx_("forward_tx_adapter", cfg_, &stats_->forward, ui_, "FWD"),
          fwd_phy_("forward_phy", cfg_, &stats_->forward, ui_),
          fwd_rx_("forward_rx_adapter", cfg_, &stats_->forward, "FWD"),
          fwd_feedback_("forward_feedback", cfg_, ui_),
          rev_tx_("reverse_tx_adapter", reverse_cfg_, &stats_->reverse, ui_, "REV"),
          rev_phy_("reverse_phy", reverse_cfg_, &stats_->reverse, ui_),
          rev_rx_("reverse_rx_adapter", reverse_cfg_, &stats_->reverse, "REV"),
          rev_feedback_("reverse_feedback", reverse_cfg_, ui_) {
        // 正向：SoC 输入 -> TX -> PHY -> RX -> 存储输出，再将反馈接回正向 TX。
        fwd_tx_.fdi_in(soc_tx_in);
        fwd_tx_.phy_out(fwd_tx_to_phy_);
        fwd_tx_.fb_in(fwd_feedback_to_tx_);
        fwd_phy_.in(fwd_tx_to_phy_);
        fwd_phy_.out(fwd_phy_to_rx_);
        fwd_rx_.phy_in(fwd_phy_to_rx_);
        fwd_rx_.fb_out(fwd_rx_to_feedback_);
        fwd_rx_.fdi_out(mem_rx_out);
        fwd_feedback_.in(fwd_rx_to_feedback_);
        fwd_feedback_.out(fwd_feedback_to_tx_);

        // 反向：存储输入 -> TX -> PHY -> RX -> SoC 输出，反馈只回到反向 TX。
        rev_tx_.fdi_in(mem_tx_in);
        rev_tx_.phy_out(rev_tx_to_phy_);
        rev_tx_.fb_in(rev_feedback_to_tx_);
        rev_phy_.in(rev_tx_to_phy_);
        rev_phy_.out(rev_phy_to_rx_);
        rev_rx_.phy_in(rev_phy_to_rx_);
        rev_rx_.fb_out(rev_rx_to_feedback_);
        rev_rx_.fdi_out(soc_rx_out);
        rev_feedback_.in(rev_rx_to_feedback_);
        rev_feedback_.out(rev_feedback_to_tx_);

        SC_THREAD(status_thread);
    }

    // 供 watchdog 等监督器调用：唤醒状态进程，在 sc_stop 前发布 Failed。
    void fail() {
        failed_ = true;
        status_event_.notify(sc_core::SC_ZERO_TIME);
    }

private:
    // 状态观察进程：训练 -> Active；历史损伤使其进入 Degraded，失败优先级最高。
    // Degraded 根据累计计数判断，即使 PHY 重新锁定也不会自动返回 Active。
    void status_thread() {
        link_state.write(static_cast<unsigned>(LinkState::Training));
        wait(static_cast<double>(cfg_.train_ui) * ui_, status_event_);
        if (failed_) {
            link_state.write(static_cast<unsigned>(LinkState::Failed));
            return;
        }
        link_state.write(static_cast<unsigned>(LinkState::Active));
        for (;;) {
            wait(static_cast<double>(std::max(1U, cfg_.serialize_ui())) * ui_, status_event_);
            if (failed_ || stats_->watchdog_fired) {
                link_state.write(static_cast<unsigned>(LinkState::Failed));
                return;
            } else if (stats_->forward.cdr_lock_loss_count != 0U ||
                       stats_->reverse.cdr_lock_loss_count != 0U ||
                       stats_->forward.deskew_failures != 0U ||
                       stats_->reverse.deskew_failures != 0U) {
                link_state.write(static_cast<unsigned>(LinkState::Degraded));
            }
        }
    }

    const Config& cfg_;
    Config reverse_cfg_;
    Stats* stats_;
    sc_core::sc_time ui_;
    bool failed_ = false;
    sc_core::sc_event status_event_;

    // 两个方向分别持有数据 FIFO 和反馈 FIFO，内部 Frame 不会跨公开端口。
    sc_core::sc_fifo<ucie_detail::Frame> fwd_tx_to_phy_;
    sc_core::sc_fifo<ucie_detail::Frame> fwd_phy_to_rx_;
    sc_core::sc_fifo<ucie_detail::FbMsg> fwd_rx_to_feedback_;
    sc_core::sc_fifo<ucie_detail::FbMsg> fwd_feedback_to_tx_;
    sc_core::sc_fifo<ucie_detail::Frame> rev_tx_to_phy_;
    sc_core::sc_fifo<ucie_detail::Frame> rev_phy_to_rx_;
    sc_core::sc_fifo<ucie_detail::FbMsg> rev_rx_to_feedback_;
    sc_core::sc_fifo<ucie_detail::FbMsg> rev_feedback_to_tx_;

    // 每个业务方向各包含 TX、PHY、RX 和反馈四个模块。
    ucie_detail::TxAdapter fwd_tx_;
    ucie_detail::PhyChannel fwd_phy_;
    ucie_detail::RxAdapter fwd_rx_;
    ucie_detail::FeedbackPath fwd_feedback_;
    ucie_detail::TxAdapter rev_tx_;
    ucie_detail::PhyChannel rev_phy_;
    ucie_detail::RxAdapter rev_rx_;
    ucie_detail::FeedbackPath rev_feedback_;
};
