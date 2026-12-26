#pragma once
#include "hbm_sim/config/model.hpp"
#include "hif2mc/adapter.hpp"
#include "hif2mc/memsim_backend.hpp"

// Only the test harness owns the clock and pin bindings. HIF operates on
// 4-byte word addresses, two 32-byte beats per command, mask=1 selects a byte.
SC_MODULE(HifMemory) {
    sc_in<bool> clk, rst_n;
    sc_signal<bool> cmd_valid, cmd_autopre, cmd_stall, go2critical_lpr, go2critical_hpr, go2critical_wr;
    sc_signal<bool> wdata_valid, wdata_end, wdata_stall, wdata_ptr_valid, wdata_ptr_addr_err;
    sc_signal<bool> rdata_valid, rdata_end, rdata_uncorr_ecc_err, rdata_addr_err, rdata_crc_err;
    sc_signal<bool> lpr_credit, hpr_credit, wr_credit;
    sc_signal<bv<2>> cmd_type, cmd_pri, cmd_length, wrecc_credit;
    sc_signal<bv<11>> cmd_latency;
    sc_signal<bv<19>> cmd_wdata_ptr, wdata_ptr;
    sc_signal<bv<32>> wdata_mask;
    sc_signal<bv<40>> cmd_addr;
    sc_signal<bv<53>> cmd_token, rdata_token;
    sc_signal<bv<256>> wdata, rdata;
    sc_event state_changed;

    static std::unique_ptr<hif2mc::Backend> backend() {
        hbm_sim::MemorySystemOptions options;
        options.controller.phy.mode = hbm_sim::MemPhyMode::Behavioral;
        options.host_response_queue_capacity = hif2mc::Config::reference_64b().max_inflight;
        auto spec = hbm_sim::config::build_model("hbm4", {{"channels", "1"}});
        return std::make_unique<hif2mc::MemSimBackend>(spec, options);
    }
    hif2mc::Adapter adapter{hif2mc::Config::reference_64b(), backend()};

    SC_CTOR(HifMemory) {
        // Re-evaluate stalls when a command or backend state changes. Consume
        // the settled signals exactly once at the same rising edge as the RTL.
        SC_METHOD(drive);
        sensitive << state_changed << rst_n << cmd_valid << cmd_type << cmd_pri
                  << cmd_token << cmd_wdata_ptr;
        SC_METHOD(advance);
        sensitive << clk.pos();
        dont_initialize();
    }
    void bind_pins(FL_RTL_DUT& dut) {
        dut.hif_cmd_valid(cmd_valid); dut.hif_cmd_type(cmd_type); dut.hif_cmd_addr(cmd_addr);
        dut.hif_cmd_pri(cmd_pri); dut.hif_cmd_token(cmd_token); dut.hif_cmd_length(cmd_length);
        dut.hif_cmd_wdata_ptr(cmd_wdata_ptr); dut.hif_cmd_autopre(cmd_autopre);
        dut.hif_cmd_latency(cmd_latency); dut.hif_cmd_stall(cmd_stall);
        dut.hif_lpr_credit(lpr_credit); dut.hif_hpr_credit(hpr_credit);
        dut.hif_wr_credit(wr_credit); dut.hif_wrecc_credit(wrecc_credit);
        dut.hif_rdata_valid(rdata_valid); dut.hif_rdata_end(rdata_end);
        dut.hif_rdata_token(rdata_token); dut.hif_rdata(rdata);
        dut.hif_rdata_uncorr_ecc_err(rdata_uncorr_ecc_err);
        dut.hif_rdata_addr_err(rdata_addr_err); dut.hif_rdata_crc_err(rdata_crc_err);
        dut.hif_wdata_valid(wdata_valid); dut.hif_wdata(wdata); dut.hif_wdata_mask(wdata_mask);
        dut.hif_wdata_end(wdata_end); dut.hif_wdata_stall(wdata_stall);
        dut.hif_wdata_ptr_valid(wdata_ptr_valid); dut.hif_wdata_ptr(wdata_ptr);
        dut.hif_wdata_ptr_addr_err(wdata_ptr_addr_err);
        dut.hif_go2critical_lpr(go2critical_lpr); dut.hif_go2critical_hpr(go2critical_hpr);
        dut.hif_go2critical_wr(go2critical_wr);
    }
    hif2mc::Inputs sample() const {
        hif2mc::Inputs i;
        i.core_ddrc_rstn = rst_n.read();
        i.hif_cmd_valid = cmd_valid.read();
        i.hif_cmd_type = cmd_type.read().to_uint();
        i.hif_cmd_addr = cmd_addr.read().to_uint64();
        i.hif_cmd_pri = cmd_pri.read().to_uint();
        i.hif_cmd_token = cmd_token.read().to_uint64();
        i.hif_cmd_length = cmd_length.read().to_uint();
        i.hif_cmd_wdata_ptr = cmd_wdata_ptr.read().to_uint();
        i.hif_cmd_autopre = cmd_autopre.read();
        i.hif_cmd_latency = cmd_latency.read().to_uint();
        i.hif_wdata_valid = wdata_valid.read();
        i.hif_wdata_end = wdata_end.read();
        i.hif_wdata_mask = wdata_mask.read().to_uint();
        to_bytes(wdata.read(), i.hif_wdata.data());
        i.hif_go2critical_lpr = go2critical_lpr.read();
        i.hif_go2critical_hpr = go2critical_hpr.read();
        i.hif_go2critical_wr = go2critical_wr.read();
        return i;
    }
    void drive() {
        const auto o = adapter.evaluate(sample());
        cmd_stall.write(o.hif_cmd_stall);
        wdata_stall.write(o.hif_wdata_stall);
        lpr_credit.write(o.hif_lpr_credit);
        hpr_credit.write(o.hif_hpr_credit);
        wr_credit.write(o.hif_wr_credit);
        wrecc_credit.write(o.hif_wrecc_credit);
        wdata_ptr_valid.write(o.hif_wdata_ptr_valid);
        wdata_ptr.write(o.hif_wdata_ptr);
        wdata_ptr_addr_err.write(o.hif_wdata_ptr_addr_err);
        rdata_valid.write(o.hif_rdata_valid);
        rdata_end.write(o.hif_rdata_end);
        rdata_token.write(o.hif_rdata_token);
        rdata.write(from_bytes<256>(o.hif_rdata.data()));
        rdata_addr_err.write(o.hif_rdata_addr_err);
        rdata_crc_err.write(o.hif_rdata_crc_err);
        rdata_uncorr_ecc_err.write(o.hif_rdata_uncorr_ecc_err);
    }
    void advance() {
        adapter.tick(sample());
        state_changed.notify(SC_ZERO_TIME);
    }
    void finish(uint64_t rd, uint64_t wr) {
        adapter.finish();
        const auto& s = adapter.stats();
        const auto& mem = static_cast<const hif2mc::MemSimBackend&>(adapter.backend()).memory_system().stats();
        std::cout << "HBM4 Behavioral: HIF read/write=" << s.completed_reads << "/" << s.completed_writes
                  << " child requests=" << s.submitted_children << " PHY read/write="
                  << mem.phy_read_completions << "/" << mem.phy_write_completions
                  << " backend ticks=" << s.backend_ticks << " address errors=" << s.address_errors << "\n";
        if (!rd || !wr || rd != s.accepted_reads || wr != s.accepted_writes ||
            rd != s.completed_reads || wr != s.completed_writes || s.address_errors ||
            !mem.phy_read_completions || !mem.phy_write_completions ||
            mem.phy_read_completions + mem.phy_write_completions != s.submitted_children)
            throw std::runtime_error("RTL, HIF and HBM4 completion counters disagree");
    }
};
