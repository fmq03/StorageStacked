// 公共定义：集中管理配置、命令行、Flit 格式、CRC 和统计，不依赖 SystemC 内核。
// 阅读顺序建议：Config 参数 -> build_flit/check_flit 封装校验 -> Stats 统计口径。
#pragma once

#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

#include "aou_format6.h"

// ---------------------------------------------------------------------------
// 调制方式与 Flit 格式：决定每 UI 携带的位数、帧长和有效载荷容量。
// ---------------------------------------------------------------------------
enum class Modulation { PAM4, NRZ };
enum class FlitFormat { Standard256, Compact68, AouFormat6 };

// ---------------------------------------------------------------------------
// 配置中心：多数成员可由命令行覆盖，字段默认值即无参数运行时的测试条件。
// ---------------------------------------------------------------------------
struct Config {
    // 业务负载：一个事务包含一条正向请求和一条反向 echo 响应。
    // --flits：内部数据模式的事务数；外部文件模式使用文件的有效记录数。
    std::uint64_t flit_count = 2000;
    // --format：standard256/compact68/aou256 分别对应 236/64/250 B FDI 内容。
    FlitFormat flit_format = FlitFormat::Standard256;
    std::string payload_file;              // --payload-file：空字符串表示内部确定性数据。
    std::string response_file;             // --response-file：可选的响应内容导出路径。
    std::uint32_t memory_delay_ui = 32;     // --memory-delay：流水线式响应延迟，单位 UI。

    // 链路几何与速率：当前模型将 rate 用于每 lane 的 UI/符号速率。
    // --lanes：并行通道数；--rate-gtps：速率；--mod：pam4 或 nrz。
    // 模型单方向容量 = lane 数 × 每 UI 位数 × rate，PAM4 的每 UI 位数为 2。
    std::uint32_t num_lanes = 16;
    double lane_rate_gtps = 24.0;
    Modulation modulation = Modulation::PAM4;

    // --fdi-queue：两端发送侧公开 FIFO 的深度；接收侧深度在 sc_main 中设定。
    std::uint32_t fdi_queue_size = 64;
    // --retry-buffer：最多暂存多少个未确认 Flit；缓存满会向上游传递背压。
    std::uint32_t retry_buffer_size = 64;   // 不超过 127，避免 8 位序号回绕歧义。

    // 时间参数均以 UI 表示；速率变化时，相同 UI 数对应的 ns 也会变化。
    // 例如 rate=24 时 1 UI 约为 0.041667 ns。
    // --tx-delay / --rx-delay：收发流水线；--channel-delay：信道传播。
    std::uint32_t tx_pipe_ui = 4;
    std::uint32_t rx_pipe_ui = 4;
    std::uint32_t channel_ui = 8;
    // --feedback-delay：独立 ACK/NAK 路径的返回延迟，不是业务响应延迟。
    std::uint32_t feedback_ui = 32;
    std::uint32_t train_ui = 512;           // --train：业务开始前的抽象训练窗口。

    // --fdi-interval：请求注入间隔，0 表示每个串行化时隙注入一个 Flit。
    std::uint32_t fdi_interval_ui = 0;

    // 信道损伤：归一化符号电平上的行为参数，尚未绑定具体封装或实测通道。
    // --sigma：加性高斯白噪声标准差；--jitter：采样抖动标准差，单位 UI。
    double awgn_sigma = 0.05;
    double jitter_sigma_ui = 0.01;
    // 抖动通过相邻符号电平变化折算成幅度扰动；此增益暂无命令行选项。
    double jitter_isi_gain = 0.40;
    // ISI 三抽头：主抽头 h0，前一个/前两个符号的后游标抽头 h1/h2。
    // h1/h2 对应 --isi1/--isi2；h0 当前只能在代码或 Config 对象中修改。
    double isi_h0 = 1.0;
    double isi_h1 = 0.08;
    double isi_h2 = 0.03;
    // --skew：每条 lane 的随机偏斜上限；--deskew：接收端容忍的偏斜上限。
    std::uint32_t lane_skew_max_ui = 2;
    std::uint32_t deskew_depth_ui = 8;
    // --extra-flit-error：每次经过 PHY 时额外随机翻转一位的概率。
    double extra_flit_error_rate = 0.0;

    // CDR 只抽象锁定状态和恢复时间，不生成恢复时钟或模拟 PLL 相位跟踪。
    // --cdr-relock：重锁等待时间；--cdr-ser：判定坏 Flit 的 SER 门限。
    std::uint32_t cdr_relock_ui = 512;
    double cdr_loss_error_fraction = 0.10;
    // --cdr-bad-flits：连续坏帧门限；--cdr-noise-mult：失锁时的噪声倍数。
    std::uint32_t cdr_loss_bad_flit_threshold = 4;
    double cdr_unlocked_noise_multiplier = 4.0;

    // --nak-repeat：重试期间每累计这么多个异常帧，重复发送期望序号的 NAK。
    std::uint32_t nak_repeat_frames = 8;

    // --seed 固定信道随机序列；--max-time 是从仿真零时刻开始的超时上限。
    std::uint32_t seed = 7;
    std::uint64_t max_time_ui = 50'000'000;
    // --verbose 输出选定事件；--csv 保存 metric,value 格式的统计表。
    bool verbose = false;
    std::string csv_path;

    // 派生参数：所有使用者共用以下公式，避免帧长、串行化时间与带宽口径分散。
    // 返回每条 lane、每 UI 的位数：PAM4 为 2，NRZ 为 1。
    std::uint32_t bits_per_ui() const {
        return modulation == Modulation::PAM4 ? 2U : 1U;
    }
    // 返回完整线上帧长，包含 Header、Payload、预留字段和 CRC。
    std::uint32_t flit_bytes() const {
        return flit_format == FlitFormat::Compact68 ? 68U : 256U;
    }
    // 返回固定 Payload 容量；短外部事务仍占完整帧，另用 valid_bytes 计数。
    std::uint32_t payload_bytes() const {
        // Standard256：2 B 帧头 + 236 B 载荷 + 4 B DLLP + 10 B 预留 + 4 B CRC。
        // Compact68：2 B 帧头 + 64 B 载荷 + 2 B CRC。
        return flit_format == FlitFormat::AouFormat6 ? 250U :
               flit_format == FlitFormat::Standard256 ? 236U : 64U;
    }
    // 将完整帧的字节数换算为位数。
    std::uint32_t flit_bits() const { return flit_bytes() * 8U; }
    // PHY 按整字节轮转分配到 lane；最繁忙的 lane 决定串行化时间。
    // Compact68/16-lane PAM4 的最长 lane 为 5 字节，即 20 UI，而非 17 UI。
    std::uint32_t serialize_ui() const {
        return ((flit_bytes() + num_lanes - 1U) / num_lanes) * (8U / bits_per_ui());
    }
    // 速率换算为飞秒；SystemC 在入口处使用 1 fs 时间分辨率。
    double ui_fs() const { return 1.0e6 / lane_rate_gtps; }  // 每 UI 的飞秒数。
    // 满载帧的格式效率；不包含重传、排队和仿真首尾开销。
    double flit_efficiency() const {
        return static_cast<double>(payload_bytes()) / static_cast<double>(flit_bytes());
    }
};

// 检查实现依赖的基本边界；这是软件参数检查，不是 UCIe 规范合规性校验。
inline void require_valid_config(const Config& cfg) {
    if (cfg.num_lanes == 0) throw std::runtime_error("num_lanes must be positive");
    if (cfg.lane_rate_gtps <= 0.0) throw std::runtime_error("lane_rate_gtps must be positive");
    if (cfg.fdi_queue_size == 0) throw std::runtime_error("fdi_queue_size must be positive");
    if (cfg.retry_buffer_size == 0 || cfg.retry_buffer_size > 127)
        throw std::runtime_error("retry_buffer_size must be in [1,127] (7-bit seq window)");
    if (cfg.flit_count == 0) throw std::runtime_error("flit_count must be positive");
    if (cfg.cdr_loss_bad_flit_threshold == 0)
        throw std::runtime_error("cdr_loss_bad_flit_threshold must be positive");
    if (cfg.nak_repeat_frames == 0)
        throw std::runtime_error("nak_repeat_frames must be positive");
}

// ---------------------------------------------------------------------------
// 命令行接口：新增参数时应同步修改 Config、print_help 和 parse_args。
// ---------------------------------------------------------------------------
// 打印可用选项、默认值与单位；参数名和输出文本保持与现有脚本兼容。
inline void print_help(const char* prog) {
    std::cout
        << "Usage: " << prog << " [options]\n"
        << "\n"
        << "UCIe SystemC link simulator: FDI + D2D Adapter + behavioral PHY.\n"
        << "\n"
        << "  --flits N            request/response transactions (default 2000)\n"
        << "  --payload-file PATH  external FDI payloads, one hex payload per line\n"
        << "  --response-file PATH write returned payloads as transaction_id,vc,hex\n"
        << "  --memory-delay N     memory-side response latency in UI (default 32)\n"
        << "  --format F           standard256 | compact68 | aou256 (default standard256)\n"
        << "  --lanes N            number of mainband lanes (default 16)\n"
        << "  --rate-gtps X        per-lane rate in GT/s (default 24)\n"
        << "  --mod M              modulation: pam4 | nrz (default pam4)\n"
        << "  --fdi-queue N        FDI TX queue depth (default 64)\n"
        << "  --retry-buffer N     retry buffer depth in flits, <=127 (default 64)\n"
        << "  --tx-delay N         TX SerDes pipeline delay in UI (default 4)\n"
        << "  --rx-delay N         RX SerDes pipeline delay in UI (default 4)\n"
        << "  --channel-delay N    channel propagation delay in UI (default 8)\n"
        << "  --feedback-delay N   ACK/NAK feedback delay in UI (default 32)\n"
        << "  --train N            link training time in UI (default 512)\n"
        << "  --fdi-interval N     FDI injection interval in UI, 0=auto (default 0)\n"
        << "  --sigma X            AWGN sigma on symbol levels (default 0.05)\n"
        << "  --jitter X           sampling jitter sigma in UI (default 0.01)\n"
        << "  --isi1 X             first post-cursor ISI tap (default 0.08)\n"
        << "  --isi2 X             second post-cursor ISI tap (default 0.03)\n"
        << "  --skew N             max random lane skew in UI (default 2)\n"
        << "  --deskew N           RX deskew tolerance in UI (default 8)\n"
        << "  --extra-flit-error X extra flit error injection probability (default 0)\n"
        << "  --cdr-relock N      CDR relock duration in UI (default 512)\n"
        << "  --cdr-ser X         CDR bad-flit SER threshold (default 0.10)\n"
        << "  --cdr-bad-flits N   consecutive bad flits causing lock loss (default 4)\n"
        << "  --cdr-noise-mult X  unlocked-state noise multiplier (default 4)\n"
        << "  --nak-repeat N      repeated NAK interval in frames (default 8)\n"
        << "  --seed N             random seed (default 7)\n"
        << "  --max-time N         stop after N UI of simulated time\n"
        << "  --csv PATH           write summary metrics CSV\n"
        << "  --verbose            print selected link events\n"
        << "  --help               show this help\n";
}

// 从默认配置开始按参数顺序覆盖；同一选项多次出现时以最后一次为准。
inline Config parse_args(int argc, char** argv) {
    Config cfg;
    // 读取紧随选项的值，并推进索引；缺少值时抛异常交给 sc_main 报错。
    auto need = [&](int& i) -> std::string {
        if (i + 1 >= argc) throw std::runtime_error(std::string("missing value for ") + argv[i]);
        return argv[++i];
    };
    for (int i = 1; i < argc; ++i) {
        const std::string a = argv[i];
        if (a == "--help") { print_help(argv[0]); std::exit(0); }
        else if (a == "--flits") cfg.flit_count = std::stoull(need(i));
        else if (a == "--payload-file") cfg.payload_file = need(i);
        else if (a == "--response-file") cfg.response_file = need(i);
        else if (a == "--memory-delay")
            cfg.memory_delay_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--format") {
            const std::string v = need(i);
            if (v == "standard256") cfg.flit_format = FlitFormat::Standard256;
            else if (v == "compact68") cfg.flit_format = FlitFormat::Compact68;
            else if (v == "aou256") cfg.flit_format = FlitFormat::AouFormat6;
            else throw std::runtime_error("unknown flit format: " + v);
        }
        else if (a == "--lanes") cfg.num_lanes = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--rate-gtps") cfg.lane_rate_gtps = std::stod(need(i));
        else if (a == "--mod") {
            const std::string v = need(i);
            if (v == "pam4") cfg.modulation = Modulation::PAM4;
            else if (v == "nrz") cfg.modulation = Modulation::NRZ;
            else throw std::runtime_error("unknown modulation: " + v);
        }
        else if (a == "--fdi-queue") cfg.fdi_queue_size = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--retry-buffer") cfg.retry_buffer_size = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--tx-delay") cfg.tx_pipe_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--rx-delay") cfg.rx_pipe_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--channel-delay") cfg.channel_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--feedback-delay") cfg.feedback_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--train") cfg.train_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--fdi-interval") cfg.fdi_interval_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--sigma") cfg.awgn_sigma = std::stod(need(i));
        else if (a == "--jitter") cfg.jitter_sigma_ui = std::stod(need(i));
        else if (a == "--isi1") cfg.isi_h1 = std::stod(need(i));
        else if (a == "--isi2") cfg.isi_h2 = std::stod(need(i));
        else if (a == "--skew") cfg.lane_skew_max_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--deskew") cfg.deskew_depth_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--extra-flit-error") cfg.extra_flit_error_rate = std::stod(need(i));
        else if (a == "--cdr-relock")
            cfg.cdr_relock_ui = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--cdr-ser") cfg.cdr_loss_error_fraction = std::stod(need(i));
        else if (a == "--cdr-bad-flits")
            cfg.cdr_loss_bad_flit_threshold =
                static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--cdr-noise-mult")
            cfg.cdr_unlocked_noise_multiplier = std::stod(need(i));
        else if (a == "--nak-repeat")
            cfg.nak_repeat_frames = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--seed") cfg.seed = static_cast<std::uint32_t>(std::stoul(need(i)));
        else if (a == "--max-time") cfg.max_time_ui = std::stoull(need(i));
        else if (a == "--csv") cfg.csv_path = need(i);
        else if (a == "--verbose") cfg.verbose = true;
        else throw std::runtime_error("unknown option: " + a);
    }
    require_valid_config(cfg);
    return cfg;
}

// ---------------------------------------------------------------------------
// CRC-16/CCITT：多项式 0x1021，初始值 0xFFFF，按高位优先逐位更新。
// ---------------------------------------------------------------------------
// 对 data 指向的 n 个字节计算 CRC；标准测试串 123456789 的结果为 0x29B1。
inline std::uint16_t crc16_ccitt(const std::uint8_t* data, std::size_t n) {
    std::uint16_t crc = 0xFFFFU;
    for (std::size_t i = 0; i < n; ++i) {
        crc = static_cast<std::uint16_t>(crc ^ (static_cast<std::uint16_t>(data[i]) << 8U));
        for (int b = 0; b < 8; ++b) {
            crc = (crc & 0x8000U) ? static_cast<std::uint16_t>((crc << 1U) ^ 0x1021U)
                                  : static_cast<std::uint16_t>(crc << 1U);
        }
    }
    return crc;
}

// 确定性整数混合函数：供测试载荷生成使用，不依赖 PHY 的随机种子。
inline std::uint64_t splitmix64(std::uint64_t x) {
    x += 0x9e3779b97f4a7c15ULL;
    x = (x ^ (x >> 30U)) * 0xbf58476d1ce4e5b9ULL;
    x = (x ^ (x >> 27U)) * 0x94d049bb133111ebULL;
    return x ^ (x >> 31U);
}

// 根据 transaction_id 填充 bytes 从 off 开始的 len 字节，调用方需保证空间足够。
// 相同事务 ID 产生相同数据；测试端点保留原始工作负载以逐字节检查端到端正确性。
inline void fill_payload(std::vector<std::uint8_t>& bytes, std::size_t off,
                         std::size_t len, std::uint64_t transaction_id) {
    std::uint64_t s = splitmix64(transaction_id ^ 0xC001D00D12345678ULL);
    for (std::size_t i = 0; i < len; ++i) {
        if (i % 8U == 0U) s = splitmix64(s + i);
        bytes[off + i] = static_cast<std::uint8_t>((s >> ((i % 8U) * 8U)) & 0xFFU);
    }
}

// ---------------------------------------------------------------------------
// Flit 封装与检查：以下字节布局是当前行为模型的具体实现。
//
// Standard256 布局：
//   [0..1]     帧头：byte0 为序号低 8 位，byte1 的 bit0 为重传标志。
//   [2..237]   236 B 有效载荷区域。
//   [238..241] 4 B DLLP，本模型填零，ACK/NAK 使用独立反馈路径。
//   [242..251] 10 B 预留区域。
//   [252..253] A 组 CRC-16，覆盖 [0..127]。
//   [254..255] B 组 CRC-16，覆盖 [128..251]。
//
// Compact68 布局：
//   [0..1]   帧头。
//   [2..65]  64 B 有效载荷区域。
//   [66..67] CRC-16，覆盖 [0..65]。
// ---------------------------------------------------------------------------
// 将业务 Payload 封装成固定长度字节帧；未填区域置零，CRC 高字节先存。
inline std::vector<std::uint8_t> build_flit(const Config& cfg, std::uint64_t seq,
                                            const std::vector<std::uint8_t>& payload,
                                            bool replay) {
    if (payload.size() > cfg.payload_bytes()) {
        throw std::runtime_error("FDI payload exceeds configured flit payload capacity");
    }
    if (cfg.flit_format == FlitFormat::AouFormat6) {
        // AoU Format 6 的 250B PLP 非连续分布；使用交付包的原始映射。
        if (payload.size() != 250U) throw std::runtime_error("AoU PLP must be exactly 250B");
        aou_format6::Payload plp{};
        std::copy(payload.begin(), payload.end(), plp.begin());
        auto frame = aou_format6::scatter(plp,
            {static_cast<std::uint8_t>(seq), static_cast<std::uint8_t>(replay ? 1 : 0)});
        const auto ca = crc16_ccitt(frame.data(), 126);
        const auto cb = crc16_ccitt(frame.data() + 128, 126);
        frame[126] = static_cast<std::uint8_t>(ca >> 8U);
        frame[127] = static_cast<std::uint8_t>(ca);
        frame[254] = static_cast<std::uint8_t>(cb >> 8U);
        frame[255] = static_cast<std::uint8_t>(cb);
        return {frame.begin(), frame.end()};
    }
    std::vector<std::uint8_t> b(cfg.flit_bytes(), 0U);
    b[0] = static_cast<std::uint8_t>(seq & 0xFFU);
    b[1] = replay ? 0x01U : 0x00U;
    std::copy(payload.begin(), payload.end(), b.begin() + 2U);
    if (cfg.flit_format == FlitFormat::Standard256) {
        const std::uint16_t ca = crc16_ccitt(b.data(), 128U);
        const std::uint16_t cb = crc16_ccitt(b.data() + 128U, 124U);
        b[252] = static_cast<std::uint8_t>(ca >> 8U); b[253] = static_cast<std::uint8_t>(ca & 0xFFU);
        b[254] = static_cast<std::uint8_t>(cb >> 8U); b[255] = static_cast<std::uint8_t>(cb & 0xFFU);
    } else {
        const std::uint16_t c = crc16_ccitt(b.data(), 66U);
        b[66] = static_cast<std::uint8_t>(c >> 8U); b[67] = static_cast<std::uint8_t>(c & 0xFFU);
    }
    return b;
}

// 解码结果：CRC 是否有效、线上 8 位序号，以及帧头中的重传标志。
struct FlitCheck {
    bool crc_ok = false;
    std::uint8_t seq8 = 0;
    bool replay_flag = false;
};

// 按同一布局重算 CRC；长度不匹配直接返回 crc_ok=false。
// 本函数只解析帧，顺序、重复包和 ACK/NAK 决策由 RxAdapter 处理。
inline FlitCheck check_flit(const Config& cfg, const std::vector<std::uint8_t>& b) {
    FlitCheck r;
    if (b.size() != cfg.flit_bytes()) return r;
    r.seq8 = b[0];
    r.replay_flag = (b[1] & 0x01U) != 0U;
    if (cfg.flit_format == FlitFormat::AouFormat6) {
        const auto ca = crc16_ccitt(b.data(), 126);
        const auto cb = crc16_ccitt(b.data() + 128, 126);
        r.crc_ok = ca == ((b[126] << 8) | b[127]) && cb == ((b[254] << 8) | b[255]);
    } else if (cfg.flit_format == FlitFormat::Standard256) {
        const std::uint16_t ca = crc16_ccitt(b.data(), 128U);
        const std::uint16_t cb = crc16_ccitt(b.data() + 128U, 124U);
        const std::uint16_t ga = static_cast<std::uint16_t>((b[252] << 8U) | b[253]);
        const std::uint16_t gb = static_cast<std::uint16_t>((b[254] << 8U) | b[255]);
        r.crc_ok = (ca == ga) && (cb == gb);
    } else {
        const std::uint16_t c = crc16_ccitt(b.data(), 66U);
        const std::uint16_t g = static_cast<std::uint16_t>((b[66] << 8U) | b[67]);
        r.crc_ok = (c == g);
    }
    return r;
}

// ---------------------------------------------------------------------------
// 统计结构：当前 SystemC 内核协作调度进程，计数器不需要线程互斥锁。
// ---------------------------------------------------------------------------
// 一个业务方向的链路统计；forward 与 reverse 分别各保存一份。
struct LinkStats {
    // 首次发送/重传次数，以及发送端收到的 ACK、NAK 和过期 NAK 次数。
    std::uint64_t tx_new_flits = 0;
    std::uint64_t tx_replay_flits = 0;
    // 累计串行化占用内核 tick；测量窗口还需加上当前未完成发送的已用时间。
    std::uint64_t tx_serialized_ticks = 0;
    std::uint64_t tx_busy_since_tick = 0;
    bool tx_serializing = false;
    std::uint64_t ack_count = 0;
    std::uint64_t nak_count = 0;
    std::uint64_t stale_nak_count = 0;
    // 接收侧 CRC 错、序号不符及已接收重复帧的丢弃次数。
    std::uint64_t crc_fail_count = 0;
    std::uint64_t seq_fail_count = 0;
    std::uint64_t duplicate_drop_count = 0;
    // 缓存满是事件次数；max_retry_buffer_occupancy 是历史最大占用帧数。
    std::uint64_t retry_buffer_full_events = 0;
    std::uint64_t max_retry_buffer_occupancy = 0;
    // 长时间无进展而触发重传的事件数；一次事件可能重发多帧，不等于重传帧数。
    std::uint64_t replay_timeout_events = 0;

    // PHY 计数包含首次发送和重传；symbol_errors 与 bit_errors 的统计阶段不同。
    // SER 来自符号判决；BER 还包含 deskew 失败及额外翻位注错的影响。
    std::uint64_t total_phy_frames = 0;
    std::uint64_t total_symbols = 0;
    std::uint64_t symbol_errors = 0;
    std::uint64_t total_bits = 0;
    std::uint64_t bit_errors = 0;
    std::uint64_t deskew_failures = 0;
    std::uint64_t extra_error_flits = 0;
    std::uint64_t cdr_lock_loss_count = 0;
};

// 全链路业务统计：请求到达、响应生成、响应返回是三个不同的完成阶段。
struct Stats {
    // 业务计数不把重传当作新的请求/响应；背压次数仅记录内置请求源等待 FIFO。
    std::uint64_t fdi_flits_generated = 0;
    std::uint64_t fdi_backpressure_events = 0;
    std::uint64_t requests_delivered = 0;
    std::uint64_t responses_generated = 0;
    std::uint64_t delivered_flits = 0;    // 已返回 SoC 的业务响应数。
    // 只累计响应的 valid_bytes，短事务补零部分不计入有效吞吐。
    std::uint64_t completed_payload_bytes = 0;
    std::uint64_t integrity_errors = 0;
    std::uint64_t forward_integrity_errors = 0;
    std::uint64_t reverse_integrity_errors = 0;

    // 独立的正向/反向链路计数，汇总指标按需要求和或取最大值。
    LinkStats forward;
    LinkStats reverse;

    // 正向：请求写入 FDI 到存储端收到；反向：响应写入 FDI 到 SoC 收到。
    std::vector<double> forward_latencies_ns;
    std::vector<double> reverse_latencies_ns;
    std::vector<double> latencies_ns;     // 请求写入 FDI 到响应返回的完整往返延迟。

    // 超时状态、最终链路状态和结束时刻；t_link_active_ns 当前为预留字段。
    // 实际吞吐统计使用 t_end_ns 减去配置中的初始训练时间。
    bool watchdog_fired = false;
    std::uint32_t final_link_state = 0;
    double t_link_active_ns = 0.0;
    double t_end_ns = 0.0;
};
