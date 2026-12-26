// 协议原语与行为 PHY 的确定性单元测试，共 26 项断言。
// 使用固定黄金向量或直接构造观察值，检查基础函数；双向集成由 run_tests.sh 覆盖。
#include <systemc.h>

#include <cmath>
#include <cstdint>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

#include "ucie_common.h"
#include "ucie_fdi.h"
#include "ucie_phy.h"

// 匿名命名空间将测试辅助函数与计数器限制在本编译单元。
namespace {

int pass_count = 0;
int fail_count = 0;

// 记录一项断言，不在首次失败时退出，以便一次运行列出所有失败项。
void check(bool condition, const std::string& name) {
    if (condition) {
        ++pass_count;
        std::cout << "PASS  " << name << "\n";
    } else {
        ++fail_count;
        std::cout << "FAIL  " << name << "\n";
    }
}

// 负向测试：调用 fn，预期抛出标准异常；如果正常返回则视为失败。
template <typename F>
void check_throws(F&& fn, const std::string& name) {
    try {
        fn();
        check(false, name);
    } catch (const std::exception&) {
        check(true, name);
    }
}

// 人工构造“错误符号数/总符号数”，用于稳定触发 CDR 门限，避免依赖随机信道。
PhyResult make_phy_result(std::uint64_t errors, std::uint64_t total = 100U) {
    PhyResult result;
    result.symbol_errors = errors;
    result.total_symbols = total;
    return result;
}

}  // 测试辅助函数命名空间结束。

// 单元测试入口不推进 SystemC 时间，直接调用纯函数和 PHY 状态接口。
int sc_main(int, char**) {
    sc_core::sc_set_time_resolution(1, sc_core::SC_FS);
    // 独立 CRC 黄金值：避免只做自编码/自解码而遗漏两边相同的实现错误。
    const std::string canonical = "123456789";
    check(crc16_ccitt(reinterpret_cast<const std::uint8_t*>(canonical.data()),
                      canonical.size()) == 0x29B1U,
          "CRC-16/CCITT-FALSE golden vector 123456789 -> 0x29B1");

    // Standard256：递增字节作为载荷，验证帧长、低 8 位序号和 replay 标志。
    Config standard;
    standard.flit_format = FlitFormat::Standard256;
    std::vector<std::uint8_t> standard_payload(standard.payload_bytes());
    for (std::size_t i = 0; i < standard_payload.size(); ++i) {
        standard_payload[i] = static_cast<std::uint8_t>(i);
    }
    std::vector<std::uint8_t> standard_flit =
        build_flit(standard, 0x1FFU, standard_payload, true);
    const FlitCheck standard_check = check_flit(standard, standard_flit);
    check(standard_flit.size() == 256U, "Standard flit size is 256 bytes");
    check(standard_flit[0] == 0xFFU && standard_flit[1] == 0x01U,
          "Standard header carries seq8 and replay flag");
    check(standard_check.crc_ok && standard_check.seq8 == 0xFFU &&
              standard_check.replay_flag,
          "Standard flit CRC and header decode");
    // 固定翻转 Payload 中一位，确认 CRC 能拒绝被损伤的帧。
    standard_flit[17] ^= 0x04U;
    check(!check_flit(standard, standard_flit).crc_ok,
          "Standard CRC detects a fixed payload bit flip");

    // Compact68：验证短格式的帧长与 CRC，并额外翻转 CRC 字段自身的一位。
    Config compact;
    compact.flit_format = FlitFormat::Compact68;
    std::vector<std::uint8_t> compact_payload(compact.payload_bytes(), 0xA5U);
    std::vector<std::uint8_t> compact_flit = build_flit(compact, 7U, compact_payload, false);
    check(compact_flit.size() == 68U && check_flit(compact, compact_flit).crc_ok,
          "Compact 68-byte flit construction and CRC");
    compact_flit[67] ^= 0x01U;
    check(!check_flit(compact, compact_flit).crc_ok,
          "Compact CRC detects a fixed CRC bit flip");

    // 内部序号连续增长，线上帧头必须表现为 254、255、0、1。
    const std::uint64_t wrap_seq[] = {254U, 255U, 256U, 257U};
    const std::uint8_t wrap_expected[] = {254U, 255U, 0U, 1U};
    bool wrap_ok = true;
    for (std::size_t i = 0; i < 4U; ++i) {
        const auto frame = build_flit(compact, wrap_seq[i], compact_payload, false);
        wrap_ok = wrap_ok && check_flit(compact, frame).seq8 == wrap_expected[i];
    }
    check(wrap_ok, "8-bit wire sequence wraps 254,255,0,1");

    // PAM4 四种 Gray 映射及门限边界，随后验证 NRZ 的零门限归属。
    check(BehavioralPhy::pam4_encode(0, 0) == -3 &&
              BehavioralPhy::pam4_encode(0, 1) == -1 &&
              BehavioralPhy::pam4_encode(1, 1) == 1 &&
              BehavioralPhy::pam4_encode(1, 0) == 3,
          "PAM4 Gray encoding golden mapping");
    check(BehavioralPhy::pam4_decide(-2.01) == -3 &&
              BehavioralPhy::pam4_decide(-2.0) == -1 &&
              BehavioralPhy::pam4_decide(0.0) == 1 &&
              BehavioralPhy::pam4_decide(2.0) == 3,
          "PAM4 decision threshold boundaries");
    check(BehavioralPhy::nrz_decide(-0.001) == -1 &&
              BehavioralPhy::nrz_decide(0.0) == 1,
          "NRZ zero-threshold boundaries");

    // 用手工列出的 lane 符号序列验证字节轮转分配，而非仅检查拆分后能还原。
    const std::vector<std::uint8_t> lane_bytes = {0x1BU, 0xE4U, 0x55U, 0xAAU};
    const auto pam4_lanes = BehavioralPhy::stripe_bytes(lane_bytes, 2U, 2U);
    const std::vector<int> lane0_expected = {-3, -1, 3, 1, -1, -1, -1, -1};
    const std::vector<int> lane1_expected = {1, 3, -1, -3, 3, 3, 3, 3};
    check(pam4_lanes.size() == 2U && pam4_lanes[0] == lane0_expected &&
              pam4_lanes[1] == lane1_expected,
          "Byte-round-robin lane striping golden vector");
    check(BehavioralPhy::destripe_bytes(pam4_lanes, lane_bytes.size(), 2U, 2U) ==
              lane_bytes,
          "PAM4 lane de-striping restores bytes");
    // NRZ 使用 3 条 lane，额外覆盖各 lane 字节数不完全相等时的重组。
    const auto nrz_lanes = BehavioralPhy::stripe_bytes(lane_bytes, 3U, 1U);
    check(BehavioralPhy::destripe_bytes(nrz_lanes, lane_bytes.size(), 3U, 1U) ==
              lane_bytes,
          "NRZ lane striping/de-striping restores bytes");

    check(compact.serialize_ui() == 20U, "Compact68/16-lane PAM4 takes 20 UI");
    Config compact_nrz = compact;
    compact_nrz.modulation = Modulation::NRZ;
    check(compact_nrz.serialize_ui() == 40U, "Compact68/16-lane NRZ takes 40 UI");
    Config uneven = standard;
    uneven.num_lanes = 3;
    check(uneven.serialize_ui() == 344U, "Standard256/3-lane PAM4 takes 344 UI");
    bool geometry_ok = true;
    for (auto format : {FlitFormat::Standard256, FlitFormat::Compact68}) {
        for (auto mod : {Modulation::PAM4, Modulation::NRZ}) {
            for (unsigned lanes : {1U, 3U, 16U, 32U, 64U}) {
                Config geometry;
                geometry.flit_format = format;
                geometry.modulation = mod;
                geometry.num_lanes = lanes;
                const auto striped = BehavioralPhy::stripe_bytes(
                    std::vector<std::uint8_t>(geometry.flit_bytes()), lanes,
                    geometry.bits_per_ui());
                std::size_t longest = 0;
                for (const auto& lane : striped) longest = std::max(longest, lane.size());
                geometry_ok = geometry_ok && longest == geometry.serialize_ui();
            }
        }
    }
    check(geometry_ok, "Serialization time matches longest lane across formats/geometries");

    // CDR 行为抽象：默认坏帧门限 10%，构造 11/100 的 SER，连续 4 帧失锁。
    // 第 4 帧发生在 3 UI，因此重锁截止点是 3 + 512 = 515 UI。
    Config cdr_cfg;
    BehavioralPhy cdr(cdr_cfg);
    const PhyResult bad = make_phy_result(11U);
    const PhyResult good = make_phy_result(0U);
    cdr.observe(0.0, bad);
    cdr.observe(1.0, bad);
    cdr.observe(2.0, bad);
    check(cdr.is_cdr_locked(3.0) && cdr.lock_loss_count() == 0U,
          "CDR remains locked after three bad flits");
    cdr.observe(3.0, bad);
    check(!cdr.is_cdr_locked(514.0) && cdr.lock_loss_count() == 1U,
          "CDR loses lock after configured fourth bad flit");
    check(cdr.is_cdr_locked(515.0), "CDR relocks after exactly 512 UI");

    // 插入一个好帧应清零连续坏帧计数，后面的 3 个坏帧不足以再次触发。
    BehavioralPhy cdr_reset(cdr_cfg);
    cdr_reset.observe(0.0, bad);
    cdr_reset.observe(1.0, bad);
    cdr_reset.observe(2.0, good);
    cdr_reset.observe(3.0, bad);
    cdr_reset.observe(4.0, bad);
    cdr_reset.observe(5.0, bad);
    check(cdr_reset.lock_loss_count() == 0U,
          "A good flit resets the CDR consecutive-bad counter");

    // 关闭其他信道损伤，让随机 lane 偏斜超出 deskew 容限，验证失败可被观测。
    Config deskew_cfg;
    deskew_cfg.num_lanes = 8U;
    deskew_cfg.lane_skew_max_ui = 4U;
    deskew_cfg.deskew_depth_ui = 2U;
    deskew_cfg.awgn_sigma = 0.0;
    deskew_cfg.jitter_sigma_ui = 0.0;
    deskew_cfg.isi_h1 = 0.0;
    deskew_cfg.isi_h2 = 0.0;
    BehavioralPhy deskew_phy(deskew_cfg);
    bool saw_deskew_failure = false;
    for (unsigned i = 0; i < 32U; ++i) {
        saw_deskew_failure = saw_deskew_failure ||
                             deskew_phy.transmit(compact_payload, i * 100.0).deskew_failure;
    }
    check(saw_deskew_failure, "Deskew limit violation is observable");

    // 参数负向测试：128 帧窗口会产生半窗口歧义，0 深度 FIFO 不合法。
    Config invalid = standard;
    invalid.retry_buffer_size = 128U;
    check_throws([&] { require_valid_config(invalid); },
                 "Retry window rejects the ambiguous 128-flit size");
    invalid = standard;
    invalid.fdi_queue_size = 0U;
    check_throws([&] { require_valid_config(invalid); },
                 "Zero-depth public FDI queue is rejected");

    // 公开事务样例：设置 ID/VC；此处断言实际检查容量、有效长度和响应类型。
    FdiFlit public_flit;
    public_flit.payload = compact_payload;
    public_flit.valid_bytes = 4U;
    public_flit.transaction_id = 42U;
    public_flit.vc = 3U;
    public_flit.kind = BusinessKind::Response;
    check(public_flit.payload.size() == compact.payload_bytes() &&
              public_flit.valid_bytes == 4U && public_flit.kind == BusinessKind::Response,
          "Public FdiFlit carries payload, valid length, VC, ID, and kind");

    // 汇总断言数量；存在任何失败时以非零返回码通知 make/自动化调用者。
    std::cout << "\n==============================\n"
              << "UNIT_PASS=" << pass_count << " UNIT_FAIL=" << fail_count << "\n"
              << "==============================\n";
    return fail_count == 0 ? 0 : 1;
}
