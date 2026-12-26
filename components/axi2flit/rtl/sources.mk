# 2026-12-10 delivery, in SystemVerilog compilation order.
AOU_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
AOU_RTL := $(addprefix $(AOU_DIR)/,aou_pkg.sv aou_sync_fifo.sv aou_chunk_fifo.sv \
            aou_flit_tx.sv aou_flit_rx.sv aou_transport.sv)
SOC_RTL := $(AOU_RTL) $(AOU_DIR)/axi2flit_soc.sv
HIF_RTL := $(AOU_RTL) $(AOU_DIR)/aou_target_core.sv $(AOU_DIR)/flit2hif_target.sv
