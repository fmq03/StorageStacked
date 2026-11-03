.DEFAULT_GOAL := rtl-test
BRIDGE_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
include $(BRIDGE_ROOT)/rtl.mk
.PHONY: lint test clean
lint: rtl-lint
test: rtl-test
clean:
	rm -rf $(BUILD)
