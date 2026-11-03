# Cross-component Bridge simulation. Source paths come from the storage manifest.
.DEFAULT_GOAL := all
STORAGE_ROOT ?= $(abspath ../..)
MANIFEST := $(STORAGE_ROOT)/python/storage_manifest.py
BRIDGE_ROOT := $(shell python3 "$(MANIFEST)" --field bridge_source)
MANIFEST_INCLUDES := $(shell python3 "$(MANIFEST)" --include-flags)
BACKEND_DIR := $(shell python3 "$(MANIFEST)" --field bridge_adapter)
RTL_ADAPTER_DIR := $(shell python3 "$(MANIFEST)" --field rtl_adapter)
SUPPORT_DIR := $(shell python3 "$(MANIFEST)" --field test_support)/bridge
MEM_SIM_DIR ?= $(shell python3 "$(MANIFEST)" --field memsim_source)
MEM_SIM_BUILD ?= build/mem_sim
SYSTEMC_HOME ?= /usr
SYSTEMC_CXX_STANDARD ?= 17
SYSTEMC_STD ?= c++$(SYSTEMC_CXX_STANDARD)
MEM_CXXSTD ?= c++20
AXI_DATA_WIDTH_CFG ?= 512
CXX ?= g++
BUILD_JOBS ?= 4
MEM_INC := $(MEM_SIM_DIR)/include
INCLUDES := -I$(SYSTEMC_HOME)/include -I$(BACKEND_DIR) -I$(RTL_ADAPTER_DIR) -I$(SUPPORT_DIR) $(MANIFEST_INCLUDES) -DAXI_DATA_WIDTH_CFG=$(AXI_DATA_WIDTH_CFG)
CXXFLAGS ?= -std=$(SYSTEMC_STD) -O2 -g -Wall -Wextra $(INCLUDES)
MEM_SIM_LIB := $(MEM_SIM_BUILD)/libhbm_sim_core.a
LDFLAGS := -L$(SYSTEMC_HOME)/lib -L$(SYSTEMC_HOME)/lib64 -lsystemc -lpthread -Wl,-rpath,$(SYSTEMC_HOME)/lib -Wl,-rpath,$(SYSTEMC_HOME)/lib64
LDFLAGS_MEM := $(LDFLAGS) $(MEM_SIM_LIB)
BUILD := build
BRIDGE_SRCS := $(shell python3 "$(MANIFEST)" --sources axi2flit)
.PHONY: all vendor mem-sim check-vendor test clean distclean help \
		rtl-lint rtl-test rtl-memsim-test rtl-full-link rtl-gem5-full-chain \
		rtl-diff rtl-model-src rtl-model-lib rtl

all: $(BUILD)/tb_vendor_smoke $(BUILD)/tb_backend_selftest $(BUILD)/tb_mem_sim_backend

help:
	@echo "make vendor    检查当前 manifest 依赖（无需复制或打补丁）"
	@echo "make mem-sim   编译 mem_sim 静态库 hbm_sim_core"
	@echo "make all       编译全部测试程序"
	@echo "make test      运行全部测试"
	@echo "make rtl-lint  对 Bridge RTL 执行 Verilator lint"
	@echo "make rtl-test  构建并运行 Bridge RTL 定向回归"
	@echo "make rtl-memsim-test  运行 RTL Bridge + 在线 mem_sim 回归"
	@echo "make rtl-full-link  运行 AXI/UCIe/RTL Bridge/mem_sim 联合仿真"
	@echo "make rtl-diff  对比 C++ Target 与 RTL Target 的确定性全链路摘要"
	@echo "make rtl-gem5-full-chain  构建 gem5 socket 到 RTL Bridge 的联合仿真"
	@echo "make rtl-model-src  生成供原生 gem5 编译的 Verilator C++ 模型"
	@echo "make rtl-model-lib  生成独立 C++ 程序可链接的 Verilator 静态库"
	@echo "make rtl       依次执行 rtl-lint 与 rtl-test"
	@echo "make clean     清理构建产物"

# ---------------------------------------------------------------- vendor

vendor:
	./scripts/vendor.sh

check-vendor:
	@python3 "$(MANIFEST)" --include-flags >/dev/null

# ---------------------------------------------------------------- mem_sim

# mem_sim 没有 install/export，CMake 里也没有开关能跳过它自己的 CLI 与测试
# 可执行文件，所以只按 target 构建我们要的那一个静态库。
$(MEM_SIM_LIB): $(shell find $(MEM_SIM_DIR)/src $(MEM_SIM_DIR)/include -type f 2>/dev/null)
	@mkdir -p $(MEM_SIM_BUILD)
	cmake -S $(MEM_SIM_DIR) -B $(MEM_SIM_BUILD) -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_COMPILER="$(CXX)" >/dev/null
	cmake --build $(MEM_SIM_BUILD) --target hbm_sim_core -j $(BUILD_JOBS)

mem-sim: $(MEM_SIM_LIB)
	@echo "hbm_sim_core 就绪：$(MEM_SIM_LIB)"

# ---------------------------------------------------------------- targets

$(BUILD)/tb_vendor_smoke: tb/tb_vendor_smoke.cpp $(BRIDGE_SRCS) | check-vendor
	@mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) $^ -o $@ $(LDFLAGS)

# P0b：后端自证。不碰 SystemC，因此可以用与 mem_sim 一致的 C++20 编译。
MEM_CXXFLAGS := -std=$(MEM_CXXSTD) -O2 -g -Wall -Wextra \
                $(filter-out -I$(SYSTEMC_HOME)/include,$(INCLUDES)) \
                -I$(BACKEND_DIR) -I$(MEM_INC)

$(BUILD)/tb_backend_selftest: tb/tb_backend_selftest.cpp $(BACKEND_DIR)/mem_backend.cpp $(MEM_SIM_LIB) | check-vendor
	@mkdir -p $(BUILD)
	$(CXX) $(MEM_CXXFLAGS) tb/tb_backend_selftest.cpp $(BACKEND_DIR)/mem_backend.cpp -o $@ $(MEM_SIM_LIB)

# mem_backend.cpp 单独以 C++20 编成 .o：它是唯一包含 mem_sim 头的 TU，而
# mem_sim 上游要求 C++20。SystemC 侧（tb 与 mem_sim_backend.cpp）必须是
# C++17，两边在链接期汇合——mem_backend.h 只暴露 C++17 干净的接口。
$(BUILD)/mem_backend.o: $(BACKEND_DIR)/mem_backend.cpp $(BACKEND_DIR)/mem_backend.h | check-vendor
	@mkdir -p $(BUILD)
	$(CXX) $(MEM_CXXFLAGS) -c $(BACKEND_DIR)/mem_backend.cpp -o $@

$(BUILD)/tb_mem_sim_backend: tb/tb_mem_sim_backend.cpp $(SUPPORT_DIR)/mem_sim_backend.cpp \
                             $(BUILD)/mem_backend.o $(MEM_SIM_LIB) | check-vendor
	@mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) tb/tb_mem_sim_backend.cpp $(SUPPORT_DIR)/mem_sim_backend.cpp \
	    $(BUILD)/mem_backend.o -o $@ $(LDFLAGS_MEM)

# P3a：gem5 在线事务协议回环。纯 C++，不碰 SystemC，也不碰 gem5 本体。
$(BUILD)/tb_socket_loopback: tb/tb_socket_loopback.cpp $(SUPPORT_DIR)/gem5_axi_socket.cpp \
                             $(SUPPORT_DIR)/gem5_axi_socket.h | check-vendor
	@mkdir -p $(BUILD)
	$(CXX) -std=c++17 -O2 -g -Wall -Wextra -pthread -I$(SUPPORT_DIR) \
	    tb/tb_socket_loopback.cpp $(SUPPORT_DIR)/gem5_axi_socket.cpp -o $@

# P2：把上游 tb_full_link 的后端换成 MemSimBackend，用它那套已验证的
# scoreboard 与 12 个用例来检验 Bridge。
SIM_DIR    := sim
FULL_LINK  := $(BUILD)/full_link_$(AXI_DATA_WIDTH_CFG)
FULL_LINK_ARGS ?=
FULL_LINK_TARGETS := $(foreach w,256 512 1024,$(BUILD)/full_link_$(w))

$(BUILD)/full_link_%: tb/tb_full_link.cpp $(SUPPORT_DIR)/mem_sim_backend.cpp \
                      $(BRIDGE_SRCS) $(BUILD)/mem_backend.o $(MEM_SIM_LIB) | check-vendor
	@mkdir -p $(BUILD) $(SIM_DIR)
	$(CXX) $(filter-out -DAXI_DATA_WIDTH_CFG=%,$(CXXFLAGS)) \
	    -DAXI_DATA_WIDTH_CFG=$* tb/tb_full_link.cpp \
	    $(SUPPORT_DIR)/mem_sim_backend.cpp $(BRIDGE_SRCS) $(BUILD)/mem_backend.o \
	    -o $@ $(LDFLAGS_MEM)

full-link: $(FULL_LINK)
	./$(FULL_LINK) $(FULL_LINK_ARGS)

# 每个位宽依次跑 RP=1/2/4，外加一次 RP=2 的压力+重放。任一失败即中止。
full-link-all:
	@for w in 256 512 1024; do \
	    $(MAKE) --no-print-directory $(BUILD)/full_link_$$w || exit 1; \
	    for rp in 1 2 4; do \
	        echo "--- width=$$w RP=$$rp ---"; \
	        ./$(BUILD)/full_link_$$w --rp $$rp > $(SIM_DIR)/full_link_$${w}_rp$${rp}.log 2>&1 || { \
	            echo "失败：width=$$w RP=$$rp"; tail -20 $(SIM_DIR)/full_link_$${w}_rp$${rp}.log; exit 1; }; \
	    done; \
	    echo "--- width=$$w RP=2 stress+replay ---"; \
	    ./$(BUILD)/full_link_$$w --rp 2 --stress --replay > $(SIM_DIR)/full_link_$${w}_rp2_stress_replay.log 2>&1 || { \
	        echo "失败：width=$$w stress+replay"; tail -20 $(SIM_DIR)/full_link_$${w}_rp2_stress_replay.log; exit 1; }; \
	done
	@echo "全链路（Bridge 后端）全部通过"

# P3b：gem5 → Bridge → mem_sim 完整链路。需要 gem5 已构建、并由外部先起
# CommMonitor 的监听 socket；见 scripts/run_gem5_chain.sh。
$(BUILD)/tb_gem5_full_chain: tb/tb_gem5_full_chain.cpp $(SUPPORT_DIR)/mem_sim_backend.cpp \
                             $(SUPPORT_DIR)/gem5_axi_agent.cpp $(SUPPORT_DIR)/gem5_axi_socket.cpp \
                             $(BRIDGE_SRCS) $(BUILD)/mem_backend.o $(MEM_SIM_LIB) | check-vendor
	@mkdir -p $(BUILD)
	$(CXX) $(CXXFLAGS) tb/tb_gem5_full_chain.cpp $(SUPPORT_DIR)/mem_sim_backend.cpp \
	    $(SUPPORT_DIR)/gem5_axi_agent.cpp $(SUPPORT_DIR)/gem5_axi_socket.cpp $(BRIDGE_SRCS) \
	    $(BUILD)/mem_backend.o -o $@ $(LDFLAGS_MEM)

# mock gem5：在真 gem5 接入前驱动整条链路，自带字节级参考模型。
$(BUILD)/mock_gem5_server: $(SUPPORT_DIR)/mock_gem5_server.cpp | check-vendor
	@mkdir -p $(BUILD)
	$(CXX) -std=c++17 -O2 -g -Wall -Wextra $< -o $@

mock-chain:
	./scripts/run_mock_chain.sh

include $(BRIDGE_ROOT)/rtl.mk

rtl-memsim-test: rtl-lint $(MEM_SIM_LIB)
	$(VERILATOR) --cc --exe --build -j $(RTL_BUILD_JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" --timing $(RTL_WARN) \
		--top-module storage_bridge_top --Mdir $(BUILD)/obj_rtl_memsim \
		-CFLAGS "-std=c++20 -O2 -I$(abspath $(BACKEND_DIR)) -I$(abspath $(MEM_INC))" \
		-LDFLAGS "-fuse-ld=bfd $(abspath $(MEM_SIM_LIB))" \
		$(RTL_TOP_SRCS) ../bridge_memsim/tb_storage_bridge_memsim.cpp \
		$(BACKEND_DIR)/mem_backend.cpp
	./$(BUILD)/obj_rtl_memsim/Vstorage_bridge_top

# P6：用与 C++ Target 相同的 12 项 AXI/UCIe 测试驱动 RTL Bridge。Verilator
# 生成的模型、SystemC transactor 和 mem_sim 在同一进程、同一时间轴中运行。
RTL_FULL_LINK_OBJ := $(BUILD)/obj_rtl_full_link
RTL_FULL_LINK_BIN := $(RTL_FULL_LINK_OBJ)/Vstorage_bridge_top
RTL_FULL_LINK_ARGS ?= --rp 1

rtl-full-link: rtl-lint $(BUILD)/mem_backend.o $(MEM_SIM_LIB) | check-vendor
	@mkdir -p $(BUILD) $(SIM_DIR)
	$(VERILATOR) --cc --exe --build -j $(RTL_BUILD_JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" --timing $(RTL_WARN) \
		--top-module storage_bridge_top --Mdir $(RTL_FULL_LINK_OBJ) \
		-CFLAGS "-std=$(SYSTEMC_STD) -O2 -DRTL_BRIDGE -DAXI_DATA_WIDTH_CFG=256 \
		-I$(abspath $(BACKEND_DIR)) -I$(abspath $(SUPPORT_DIR)) -I$(abspath $(RTL_ADAPTER_DIR)) $(MANIFEST_INCLUDES) \
		-I$(abspath $(SYSTEMC_HOME)/include)" \
		-LDFLAGS "-fuse-ld=bfd $(abspath $(BUILD)/mem_backend.o) \
		$(abspath $(MEM_SIM_LIB)) -L$(abspath $(SYSTEMC_HOME)/lib) -L$(abspath $(SYSTEMC_HOME)/lib64) \
		-lsystemc -lpthread -Wl,-rpath,$(abspath $(SYSTEMC_HOME)/lib) -Wl,-rpath,$(abspath $(SYSTEMC_HOME)/lib64)" \
		$(RTL_TOP_SRCS) tb/tb_full_link.cpp $(RTL_ADAPTER_DIR)/rtl_bridge_systemc.cpp \
		$(BRIDGE_SRCS)
	./$(RTL_FULL_LINK_BIN) $(RTL_FULL_LINK_ARGS)

rtl-diff: $(BUILD)/full_link_256 rtl-full-link
	bash scripts/rtl_diff.sh

# P7：socket/gem5 入口切换到 RTL Bridge。该目标只构建；运行由
# scripts/run_mock_chain.sh 或 scripts/run_gem5_chain.sh 负责启动对端 server。
RTL_GEM5_OBJ := $(BUILD)/obj_rtl_gem5_chain
RTL_GEM5_BIN := $(RTL_GEM5_OBJ)/Vstorage_bridge_top

$(RTL_GEM5_BIN): $(RTL_TOP_SRCS) tb/tb_gem5_full_chain.cpp \
		$(RTL_ADAPTER_DIR)/rtl_bridge_systemc.cpp $(RTL_ADAPTER_DIR)/rtl_bridge_systemc.h \
		$(SUPPORT_DIR)/gem5_axi_agent.cpp $(SUPPORT_DIR)/gem5_axi_agent.h \
		$(SUPPORT_DIR)/gem5_axi_socket.cpp $(SUPPORT_DIR)/gem5_axi_socket.h \
		$(BRIDGE_SRCS) $(BUILD)/mem_backend.o $(MEM_SIM_LIB) | check-vendor
	@mkdir -p $(BUILD) $(SIM_DIR)
	$(VERILATOR) --cc --exe --build -j $(RTL_BUILD_JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" --timing $(RTL_WARN) \
		--top-module storage_bridge_top --Mdir $(RTL_GEM5_OBJ) \
		-CFLAGS "-std=$(SYSTEMC_STD) -O2 -DRTL_BRIDGE -DAXI_DATA_WIDTH_CFG=256 \
		-I$(abspath $(BACKEND_DIR)) -I$(abspath $(SUPPORT_DIR)) -I$(abspath $(RTL_ADAPTER_DIR)) $(MANIFEST_INCLUDES) \
		-I$(abspath $(SYSTEMC_HOME)/include)" \
		-LDFLAGS "-fuse-ld=bfd $(abspath $(BUILD)/mem_backend.o) \
		$(abspath $(MEM_SIM_LIB)) -L$(abspath $(SYSTEMC_HOME)/lib) -L$(abspath $(SYSTEMC_HOME)/lib64) \
		-lsystemc -lpthread -Wl,-rpath,$(abspath $(SYSTEMC_HOME)/lib) -Wl,-rpath,$(abspath $(SYSTEMC_HOME)/lib64)" \
		$(RTL_TOP_SRCS) tb/tb_gem5_full_chain.cpp $(RTL_ADAPTER_DIR)/rtl_bridge_systemc.cpp \
		$(SUPPORT_DIR)/gem5_axi_agent.cpp $(SUPPORT_DIR)/gem5_axi_socket.cpp $(BRIDGE_SRCS)

rtl-gem5-full-chain: rtl-lint $(RTL_GEM5_BIN)

rtl: rtl-lint rtl-test rtl-memsim-test rtl-full-link rtl-gem5-full-chain

test: all
	./$(BUILD)/tb_vendor_smoke
	./$(BUILD)/tb_backend_selftest
	./$(BUILD)/tb_mem_sim_backend

clean:
	rm -rf $(BUILD)

distclean: clean
	@echo "依赖直接引用当前源码，无 vendor 副本"
