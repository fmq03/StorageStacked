#include "hif_master.hpp"
#include "hbm_sim/config/model.hpp"
#include "hif2mc/memsim_backend.hpp"
#include <iostream>
#include <stdexcept>
using namespace hif2mc;
using hif2mc::example::Master;
using hif2mc::example::pattern;
namespace {
void check(bool yes, const std::string &name) {
  if (!yes) throw std::runtime_error(name);
}
void test_real_memsim(bool behavioral, int stacks) {
  auto c = Config::reference_64b();
  auto spec = hbm_sim::config::build_model("hbm4", {{"channels", "1"}});
  hbm_sim::MemorySystemOptions options;
  options.stack_count = stacks;
  options.stack_ingress_buffer_size = 1;
  options.stack_dispatch_width = 1;
  options.controller.read_buffer_size = 1;
  options.controller.write_buffer_size = 1;
  options.controller.phy.mode = behavioral ? hbm_sim::MemPhyMode::Behavioral
                                           : hbm_sim::MemPhyMode::Direct;
  options.controller.phy.reset_cycles = 4;
  options.controller.phy.initialization_cycles = 4;
  options.controller.phy.training_cycles = 8;
  options.host_response_queue_capacity = 2;
  auto b = std::make_unique<MemSimBackend>(spec, options);
  auto *mem = b.get();
  Adapter a(c, std::move(b));
  Master m(a, c);
  const auto token = (std::uint64_t(1) << 52) | 55;
  auto original = pattern(64, 3), update = pattern(64, 99);
  Bytes mask(64);
  for (std::size_t n = 0; n < 64; ++n)
    mask[n] = n % 2;
  m.write(0x1000, 22, original, Bytes(64, 1));
  m.read(0x1000, token, true);
  m.run();
  check(m.reads[token] == original,
        "real mem_sim byte order or read-after-write");
  m.write(0x1000, 23, update, mask);
  m.read(0x1000, token + 1);
  m.run();
  auto expected = original;
  for (std::size_t n = 0; n < 64; ++n)
    if (mask[n])
      expected[n] = update[n];
  check(m.reads[token + 1] == expected, "real mem_sim mask update");
  Bytes rmw_mask(64);
  for (std::size_t n = 0; n < 64; ++n)
    rmw_mask[n] = n % 3 == 0;
  m.write(0x1000, 24, original, rmw_mask, true);
  m.read(0x1000, token + 2);
  m.run();
  for (std::size_t n = 0; n < 64; ++n)
    if (rmw_mask[n])
      expected[n] = original[n];
  check(m.reads[token + 2] == expected, "real mem_sim RMW");
  if (stacks == 2) {
    m.write(0x1100, 25, update, Bytes(64, 1));
    m.read(0x1100, token + 3);
    m.run();
    check(m.reads[token + 3] == update, "multi-stack routing");
  }
  for (unsigned n = 0; n < 20; ++n)
    m.read(0x2000 + 64 * n, 500 + n);
  m.run();
  a.finish();
  check(a.stats().submission_retries > 0,
        "real backend backpressure not exercised");
  check(a.stats().credit_fallbacks == 0,
        "issued events missing for non-forwarded requests");
  const auto &stats = mem->memory_system().stats();
  if (behavioral)
    check(stats.phy_read_completions > 0 && stats.phy_write_completions > 0,
          "PHY not exercised");
  else
    check(stats.phy_read_completions == 0,
          "Direct unexpectedly used behavioral PHY");
  check(stats.completed_reads >= 46 && stats.completed_writes >= 6,
        "backend completion counts");
}
} // namespace
int main() {
  try {
    test_real_memsim(false, 1);
    std::cout << "[PASS] mem_sim direct\n";
    test_real_memsim(true, 1);
    std::cout << "[PASS] mem_sim behavioral PHY\n";
    test_real_memsim(true, 2);
    std::cout << "[PASS] mem_sim multi-stack behavioral PHY\n";
    std::cout << "3 scenarios passed\n";
  } catch (const std::exception &e) {
    std::cerr << "[FAIL] " << e.what() << '\n';
    return 1;
  }
}
