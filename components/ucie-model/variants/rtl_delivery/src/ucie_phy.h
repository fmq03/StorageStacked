// 行为级 PHY：字节与符号转换、lane 分配、PAM4/NRZ、信道损伤、判决与 CDR 抽象。
// 本文件为纯 C++，每次调用处理一个 Flit；SystemC 等待时间由 ucie_link.h 表达。
// 计算的是离散符号电平，不产生模拟电压波形、眼图或实际恢复时钟。
#pragma once

#include <algorithm>
#include <array>
#include <random>
#include <vector>

#include "ucie_common.h"

// 单次传输结果：受损后的字节、误码数量，以及偏斜/CDR 状态。
struct PhyResult {
    // RX 字节已包含符号判决、deskew 失败和额外翻位注错的最终影响。
    std::vector<std::uint8_t> rx_bytes;
    // 符号错误在判决阶段计数；位错误在全部损伤施加后与发送字节比较。
    std::uint64_t total_symbols = 0;
    std::uint64_t symbol_errors = 0;
    std::uint64_t bit_errors = 0;
    // 最大 lane 偏斜还会被 PhyChannel 加到传播延迟中。
    std::uint32_t max_skew_ui = 0;
    bool deskew_failure = false;
    bool extra_error = false;
    // 记录调用 transmit 时的锁定状态，不代表模拟 PLL 的实际输出。
    bool cdr_locked = true;
};

// 每个传输方向独立实例化；配置引用必须在 PHY 的整个生命周期内有效。
class BehavioralPhy {
public:
    // 外层索引为 lane，内层为该 lane 按时间排列的离散电平序列。
    using LaneLevels = std::vector<std::vector<int>>;

    // 固定种子使同一配置可复现；高斯变量后续乘以配置中的标准差。
    explicit BehavioralPhy(const Config& cfg)
        : cfg_(cfg),
          rng_(cfg.seed),
          gauss_(0.0, 1.0),
          unit_(0.0, 1.0),
          skew_dist_(0, cfg.lane_skew_max_ui) {}

    // 对一个完整 Flit 施加符号级损伤；now_ui 是调用时刻，单位 UI。
    // 当前 PhyChannel 在 Adapter 完成串行化等待后调用本函数。
    PhyResult transmit(const std::vector<std::uint8_t>& tx_bytes, double now_ui) {
        PhyResult r;
        r.cdr_locked = is_cdr_locked(now_ui);

        const std::uint32_t lanes = cfg_.num_lanes;
        const std::uint32_t bps = cfg_.bits_per_ui();   // 每符号位数：PAM4=2，NRZ=1。

        // 按字节轮转分配：字节 i 属于 lane i % lanes，并按高位优先转成符号。
        const LaneLevels lane_levels = stripe_bytes(tx_bytes, lanes, bps);

        // 每帧为各 lane 抽取整数 UI 偏斜；任一 lane 超过容限即标记 deskew 失败。
        // 当前不在 lane 数组中插入空符号，偏斜通过延迟与翻位错误抽象体现。
        for (std::uint32_t lane = 0; lane < lanes; ++lane) {
            const std::uint32_t skew = skew_dist_(rng_);
            r.max_skew_ui = std::max(r.max_skew_ui, skew);
            if (skew > cfg_.deskew_depth_ui) r.deskew_failure = true;
        }

        // 失锁通过放大 AWGN 表达接收质量下降；这里没有相位误差反馈环路。
        const double sigma = r.cdr_locked
                                 ? cfg_.awgn_sigma
                                 : cfg_.awgn_sigma * cfg_.cdr_unlocked_noise_multiplier;

        // 对每条 lane 的符号流施加三抽头 ISI、AWGN 和与电平跳变相关的抖动。
        // 每次 transmit 都从帧首重新取历史，ISI 的符号记忆不跨 Flit 保存。
        std::vector<std::vector<int>> lane_rx(lanes);
        for (std::uint32_t lane = 0; lane < lanes; ++lane) {
            const auto& lv = lane_levels[lane];
            lane_rx[lane].resize(lv.size());
            for (std::size_t k = 0; k < lv.size(); ++k) {
                const double x0 = static_cast<double>(lv[k]);
                const double x1 = (k >= 1) ? static_cast<double>(lv[k - 1]) : 0.0;
                const double x2 = (k >= 2) ? static_cast<double>(lv[k - 2]) : 0.0;
                const double jitter_ui = cfg_.jitter_sigma_ui * gauss_(rng_);
                // y = h0*x[k] + h1*x[k-1] + h2*x[k-2] + 噪声 + 抖动等效扰动。
                double y = cfg_.isi_h0 * x0 + cfg_.isi_h1 * x1 + cfg_.isi_h2 * x2;
                y += sigma * gauss_(rng_);
                y += cfg_.jitter_isi_gain * jitter_ui * (x0 - x1);

                // 硬判决回到离散电平；SER 由判决电平是否等于原符号计算。
                const int decided = (bps == 2U) ? pam4_decide(y) : nrz_decide(y);
                lane_rx[lane][k] = decided;
                ++r.total_symbols;
                if (decided != lv[k]) ++r.symbol_errors;
            }
        }

        // 将各 lane 的判决结果按原字节顺序重组，再施加独立的帧级翻位错误。
        r.rx_bytes = destripe_bytes(lane_rx, tx_bytes.size(), lanes, bps);

        if (r.deskew_failure) flip_random_bit(r.rx_bytes);
        if (unit_(rng_) < cfg_.extra_flit_error_rate) {
            r.extra_error = true;
            flip_random_bit(r.rx_bytes);
        }

        // 逐字节异或并统计置位数，得到最终 bit_errors；这与 CRC 检错次数不同。
        for (std::size_t i = 0; i < tx_bytes.size(); ++i) {
            r.bit_errors += static_cast<std::uint64_t>(
                __builtin_popcount(static_cast<unsigned>(tx_bytes[i] ^ r.rx_bytes[i])));
        }
        return r;
    }

    // 用每帧 SER 驱动 CDR 行为状态：连续坏帧达到门限后设置重锁截止时间。
    // arrival_ui 为外部传入的观察时间；当前调用者使用本次 PHY 处理时刻。
    void observe(double arrival_ui, const PhyResult& r) {
        const double frac = r.total_symbols == 0
                                ? 0.0
                                : static_cast<double>(r.symbol_errors) /
                                      static_cast<double>(r.total_symbols);
        // 严格大于门限才算坏帧；中间出现好帧会清空连续坏帧计数。
        if (frac > cfg_.cdr_loss_error_fraction) {
            ++bad_streak_;
        } else {
            bad_streak_ = 0;
        }
        // 失锁期间再次满足门限，也会增加计数并从当前时刻重新延长重锁窗口。
        if (bad_streak_ >= cfg_.cdr_loss_bad_flit_threshold) {
            ++lock_loss_count_;
            relock_until_ui_ = arrival_ui + static_cast<double>(cfg_.cdr_relock_ui);
            bad_streak_ = 0;
        }
    }

    // 时间到达截止点即视为重锁；并不检查采样相位是否收敛。
    bool is_cdr_locked(double now_ui) const { return now_ui >= relock_until_ui_; }
    // 返回自实例创建以来触发失锁窗口的累计次数。
    std::uint64_t lock_loss_count() const { return lock_loss_count_; }

public:
    // 串行化行为：按字节轮转分 lane，每字节拆为 4 个 PAM4 或 8 个 NRZ 符号。
    // 输入为完整帧字节，返回各 lane 的电平数组；时间等待由上层 Adapter 负责。
    static LaneLevels stripe_bytes(const std::vector<std::uint8_t>& bytes,
                                   std::uint32_t lanes, std::uint32_t bits_per_symbol) {
        if (lanes == 0U || (bits_per_symbol != 1U && bits_per_symbol != 2U)) {
            throw std::runtime_error("invalid lane mapping geometry");
        }
        LaneLevels levels(lanes);
        for (std::size_t i = 0; i < bytes.size(); ++i) {
            const std::uint32_t lane = static_cast<std::uint32_t>(i % lanes);
            for (int bit = 8 - static_cast<int>(bits_per_symbol); bit >= 0;
                 bit -= static_cast<int>(bits_per_symbol)) {
                if (bits_per_symbol == 2U) {
                    levels[lane].push_back(pam4_encode((bytes[i] >> (bit + 1)) & 1U,
                                                       (bytes[i] >> bit) & 1U));
                } else {
                    levels[lane].push_back(((bytes[i] >> bit) & 1U) ? 1 : -1);
                }
            }
        }
        return levels;
    }

    // 并行重组行为：按同样的轮转顺序消费各 lane 符号，恢复 byte_count 个字节。
    // lane_pos 分别记录每条 lane 已消费的位置，避免不同 lane 相互影响。
    static std::vector<std::uint8_t> destripe_bytes(const LaneLevels& levels,
                                                    std::size_t byte_count,
                                                    std::uint32_t lanes,
                                                    std::uint32_t bits_per_symbol) {
        if (lanes == 0U || levels.size() != lanes ||
            (bits_per_symbol != 1U && bits_per_symbol != 2U)) {
            throw std::runtime_error("invalid lane de-mapping geometry");
        }
        std::vector<std::uint8_t> bytes(byte_count, 0U);
        std::vector<std::size_t> lane_pos(lanes, 0U);
        const int symbols_per_byte = 8 / static_cast<int>(bits_per_symbol);
        for (std::size_t i = 0; i < byte_count; ++i) {
            const std::uint32_t lane = static_cast<std::uint32_t>(i % lanes);
            std::uint8_t byte = 0;
            for (int symbol = 0; symbol < symbols_per_byte; ++symbol) {
                if (lane_pos[lane] >= levels[lane].size()) {
                    throw std::runtime_error("lane stream is shorter than requested byte count");
                }
                const int level = levels[lane][lane_pos[lane]++];
                if (bits_per_symbol == 2U) {
                    const auto bits = pam4_bits(level);
                    byte = static_cast<std::uint8_t>((byte << 2U) |
                                                     (bits[0] << 1U) | bits[1]);
                } else {
                    byte = static_cast<std::uint8_t>((byte << 1U) |
                                                     (level > 0 ? 1U : 0U));
                }
            }
            bytes[i] = byte;
        }
        return bytes;
    }

    // 将一组高/低位映射为归一化 PAM4 电平，相邻电平只改变一个 bit。
    static int pam4_encode(std::uint8_t b0, std::uint8_t b1) {
        // Gray 映射：00 -> -3，01 -> -1，11 -> +1，10 -> +3。
        if (b0 == 0 && b1 == 0) return -3;
        if (b0 == 0 && b1 == 1) return -1;
        if (b0 == 1 && b1 == 1) return 1;
        return 3;
    }
    // PAM4 硬判决门限为 -2、0、2；恰好位于门限时选择较高电平。
    static int pam4_decide(double y) {
        if (y < -2.0) return -3;
        if (y < 0.0) return -1;
        if (y < 2.0) return 1;
        return 3;
    }
    // 对判决后的四种合法电平执行 Gray 反映射，返回高位、低位。
    static std::array<std::uint8_t, 2> pam4_bits(int lvl) {
        if (lvl == -3) return {0, 0};
        if (lvl == -1) return {0, 1};
        if (lvl == 1) return {1, 1};
        return {1, 0};
    }
    // NRZ 在零门限判决，零值归入正电平。
    static int nrz_decide(double y) { return y < 0.0 ? -1 : 1; }

private:
    // 从整帧所有 bit 中均匀选择一位翻转，可能落在帧头、Payload 或 CRC 上。
    void flip_random_bit(std::vector<std::uint8_t>& bytes) {
        if (bytes.empty()) return;
        std::uniform_int_distribution<std::size_t> d(0, bytes.size() * 8U - 1U);
        const std::size_t idx = d(rng_);
        bytes[idx / 8U] ^= static_cast<std::uint8_t>(1U << (idx % 8U));
    }

    // 该方向专用的配置与随机流；正反向不同种子的派生在 UcieLink 中完成。
    const Config& cfg_;
    std::mt19937_64 rng_;
    std::normal_distribution<double> gauss_;
    std::uniform_real_distribution<double> unit_;
    std::uniform_int_distribution<std::uint32_t> skew_dist_;

    // 连续坏帧数、重锁截止时间和累计失锁次数构成全部 CDR 状态。
    double relock_until_ui_ = 0.0;
    std::uint32_t bad_streak_ = 0;
    std::uint64_t lock_loss_count_ = 0;
};
