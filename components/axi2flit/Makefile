# Component-only regression; cross-component tests are owned by storage integration.
.PHONY: preflight test-all golden-all wire-all boundary-all perf-all config-check reference-check clean
preflight test-all golden-all wire-all boundary-all perf-all config-check reference-check clean:
	$(MAKE) -C systemc $@

.PHONY: rtl-axi2flit rtl-flit2hif
rtl-axi2flit rtl-flit2hif:
	$(MAKE) -C rtl/tests $(@:rtl-%=%)
