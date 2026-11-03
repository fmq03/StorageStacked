# Shared RTL source list and standalone build rules; no sibling component dependency.
BUILD ?= build
CXX ?= g++
RTL_BUILD_JOBS ?= 4
.PHONY: rtl-lint rtl-test rtl-model-src rtl-model-lib
# ---------------------------------------------------------------- RTL Bridge

VERILATOR ?= verilator
RTL_DIR := $(BRIDGE_ROOT)/rtl
RTL_TB_DIR := $(BRIDGE_ROOT)/tests
RTL_SRCS := $(RTL_DIR)/bridge_pkg.sv \
	$(RTL_DIR)/fdi_rx_unpack.sv \
	$(RTL_DIR)/aou_msg_decode.sv \
	$(RTL_DIR)/storage_bridge_rx.sv
RTL_TOP_SRCS := $(RTL_SRCS) \
	$(RTL_DIR)/bridge_credit_mgr.sv \
	$(RTL_DIR)/bridge_fifo.sv \
	$(RTL_DIR)/bridge_req_buffer.sv \
	$(RTL_DIR)/bridge_scheduler.sv \
	$(RTL_DIR)/bridge_write_fsm.sv \
	$(RTL_DIR)/bridge_read_fsm.sv \
	$(RTL_DIR)/bridge_outstanding.sv \
	$(RTL_DIR)/bridge_reorder_buffer.sv \
	$(RTL_DIR)/bridge_response_gen.sv \
	$(RTL_DIR)/bridge_assertions.sv \
	$(RTL_DIR)/bridge_transaction_engine.sv \
	$(RTL_DIR)/fdi_tx_packer.sv \
	$(RTL_DIR)/storage_bridge_top.sv
RTL_WARN := -Wall -Wno-fatal -Wno-SYNCASYNCNET
VERILATOR_ROOT ?= $(shell $(VERILATOR) -V 2>/dev/null | \
	sed -n 's/^ *VERILATOR_ROOT *= *//p' | tail -1)
RTL_MODEL_DIR := $(BUILD)/rtl_model
RTL_MODEL_LIB := $(RTL_MODEL_DIR)/libstorage_bridge_rtl.a
RTL_MODEL_HEADER := $(RTL_MODEL_DIR)/Vstorage_bridge_top.h

rtl-lint:
	$(VERILATOR) --lint-only --timing $(RTL_WARN) \
		--top-module storage_bridge_top $(RTL_TOP_SRCS)

$(RTL_MODEL_HEADER): $(RTL_TOP_SRCS) Makefile
	@mkdir -p $(RTL_MODEL_DIR)
	$(VERILATOR) --cc --timing $(RTL_WARN) -GRP_COUNT=4 \
		--top-module storage_bridge_top \
		--Mdir $(RTL_MODEL_DIR) $(RTL_TOP_SRCS)

rtl-model-src: $(RTL_MODEL_HEADER)

$(RTL_MODEL_LIB): $(RTL_MODEL_HEADER)
	$(MAKE) -C $(RTL_MODEL_DIR) -f Vstorage_bridge_top.mk \
		CXX="$(CXX)" LINK="$(CXX)" Vstorage_bridge_top__ALL.a
	$(CXX) -std=c++17 -O2 -I$(VERILATOR_ROOT)/include \
		-c $(VERILATOR_ROOT)/include/verilated.cpp -o $(RTL_MODEL_DIR)/verilated.o
	$(CXX) -std=c++17 -O2 -I$(VERILATOR_ROOT)/include \
		-c $(VERILATOR_ROOT)/include/verilated_threads.cpp \
		-o $(RTL_MODEL_DIR)/verilated_threads.o
	cp $(RTL_MODEL_DIR)/Vstorage_bridge_top__ALL.a $(RTL_MODEL_LIB)
	ar rcs $(RTL_MODEL_LIB) $(RTL_MODEL_DIR)/verilated.o \
		$(RTL_MODEL_DIR)/verilated_threads.o

rtl-model-lib: $(RTL_MODEL_LIB)

rtl-test: rtl-lint
	@mkdir -p $(BUILD)
	$(VERILATOR) --cc --exe --build -j $(RTL_BUILD_JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" --timing $(RTL_WARN) \
		--top-module storage_bridge_rx --Mdir $(BUILD)/obj_rtl_rx \
		-CFLAGS "-std=c++17 -O2" -LDFLAGS "-fuse-ld=bfd" $(RTL_SRCS) \
		$(RTL_TB_DIR)/tb_storage_bridge_rx.cpp
	$(BUILD)/obj_rtl_rx/Vstorage_bridge_rx
	$(VERILATOR) --cc --exe --build -j $(RTL_BUILD_JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" --timing $(RTL_WARN) \
		--top-module storage_bridge_top --Mdir $(BUILD)/obj_rtl_top \
		-CFLAGS "-std=c++17 -O2" -LDFLAGS "-fuse-ld=bfd" $(RTL_TOP_SRCS) \
		$(RTL_TB_DIR)/tb_storage_bridge_top.cpp
	$(BUILD)/obj_rtl_top/Vstorage_bridge_top
	$(VERILATOR) --cc --exe --build -j $(RTL_BUILD_JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" --timing $(RTL_WARN) -GRP_COUNT=2 \
		--top-module storage_bridge_top --Mdir $(BUILD)/obj_rtl_top_rp2 \
		-CFLAGS "-std=c++17 -O2 -DTEST_RP2" -LDFLAGS "-fuse-ld=bfd" \
		$(RTL_TOP_SRCS) $(RTL_TB_DIR)/tb_storage_bridge_top.cpp
	$(BUILD)/obj_rtl_top_rp2/Vstorage_bridge_top
	$(VERILATOR) --cc --exe --build -j $(RTL_BUILD_JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" --timing $(RTL_WARN) -GRP_COUNT=2 \
		-GREQUEST_GRANULES=12 -GWDATA_GRANULES=64 \
		--top-module bridge_credit_mgr --Mdir $(BUILD)/obj_rtl_credit_rp2 \
		-CFLAGS "-std=c++17 -O2" -LDFLAGS "-fuse-ld=bfd" \
		$(RTL_DIR)/bridge_pkg.sv $(RTL_DIR)/bridge_credit_mgr.sv \
		$(RTL_TB_DIR)/tb_bridge_credit_mgr.cpp
	$(BUILD)/obj_rtl_credit_rp2/Vbridge_credit_mgr
	$(VERILATOR) --cc --exe --build -j $(RTL_BUILD_JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" --timing $(RTL_WARN) \
		--top-module fdi_tx_packer --Mdir $(BUILD)/obj_rtl_tx \
		-CFLAGS "-std=c++17 -O2" -LDFLAGS "-fuse-ld=bfd" \
		$(RTL_DIR)/bridge_pkg.sv $(RTL_DIR)/fdi_tx_packer.sv \
		$(RTL_TB_DIR)/tb_fdi_tx_packer.cpp
	$(BUILD)/obj_rtl_tx/Vfdi_tx_packer
