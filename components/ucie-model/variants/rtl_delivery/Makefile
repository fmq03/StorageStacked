BUILD ?= build
SUMMARY_DIR ?= $(BUILD)/validation
SYSTEMC_CXX_STANDARD ?= 17
CXXFLAGS ?= -O2 -Wall -Wextra
PYTHON ?= python3

COMMON := ../../../../common
CHECK := $(PYTHON) $(COMMON)/verif/summary.py
SIM := $(BUILD)/ucie_sc_sim
UNIT := $(BUILD)/ucie_unit_tests
HEADERS := $(wildcard src/*.h) $(COMMON)/interfaces/aou_format6.h
SYSTEMC_LIB := $(firstword $(wildcard $(SYSTEMC_HOME)/lib/libsystemc.so $(SYSTEMC_HOME)/lib/libsystemc.a \
                                     $(SYSTEMC_HOME)/lib64/libsystemc.so $(SYSTEMC_HOME)/lib64/libsystemc.a))

.PHONY: all unit-test replay-test validate FORCE
all: $(SIM) $(UNIT)

# Rebuild when the caller selects another kernel or compiler.
FORCE:

$(SIM): src/ucie_systemc_main.cpp
$(UNIT): src/ucie_unit_tests.cpp
$(SIM) $(UNIT): $(HEADERS) FORCE
	@test -f "$(SYSTEMC_HOME)/include/systemc" && test -n "$(SYSTEMC_LIB)" || { echo "Set SYSTEMC_HOME to the SystemC prefix" >&2; exit 1; }
	@mkdir -p "$(BUILD)"
	$(CXX) $(CXXFLAGS) -std=c++$(SYSTEMC_CXX_STANDARD) -I$(COMMON)/interfaces \
	    -I"$(SYSTEMC_HOME)/include" "$(filter %.cpp,$^)" -o "$@" \
	    -Wl,-rpath,"$(dir $(SYSTEMC_LIB))" "$(SYSTEMC_LIB)" -lpthread

unit-test: $(UNIT)
	"$(UNIT)"

replay-test: $(SIM)
	$(PYTHON) check_link.py "$(SIM)" "$(SUMMARY_DIR)"

validate: all
	$(CHECK) init --directory "$(SUMMARY_DIR)" --expected 2
	@status=0; \
	$(CHECK) run --directory "$(SUMMARY_DIR)" --name unit \
	    --counts '^UNIT_PASS=([0-9]+) UNIT_FAIL=([0-9]+)$$' -- "$(UNIT)" || status=1; \
	$(CHECK) run --directory "$(SUMMARY_DIR)" --name link --require '^\[PASS\] replay' \
	    -- $(PYTHON) check_link.py "$(SIM)" "$(SUMMARY_DIR)" || status=1; \
	$(CHECK) finish --directory "$(SUMMARY_DIR)" --expected 2 --names unit link || status=1; \
	exit $$status
