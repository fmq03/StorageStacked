include ../sources.mk

BUILD ?= ../build
VERILATOR ?= verilator
JOBS ?= 4

.PHONY: all axi2flit flit2hif
all: axi2flit flit2hif
axi2flit: RTL := $(SOC_RTL)
flit2hif: RTL := $(HIF_RTL)
axi2flit flit2hif:
	mkdir -p "$(BUILD)/$@"
	$(VERILATOR) --binary --timing --assert --timescale 1ns/1fs --unroll-count 2048 \
		-Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -CFLAGS "-std=c++20" \
		-j $(JOBS) -MAKEFLAGS "CXX=$(CXX) LINK=$(CXX)" \
		--Mdir "$(BUILD)/$@" --top-module tb_$@ $(RTL) aou_peer.sv tb_$@.sv
	"$(BUILD)/$@/Vtb_$@"
