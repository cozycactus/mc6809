ROOT := ../..
BUILD ?= /tmp/mc6809-h3000-conformance
SIM := $(BUILD)/tb_mc6809is_conformance
RTL := $(ROOT)/mc6809is.v
TB := tb_mc6809is_conformance.v
TESTS := SWI3 NMI_MASK RESET_LATCHES INTERRUPT_AVMA READ_INDEPENDENT

.PHONY: test lint synth $(addprefix test-,$(TESTS))

test: $(addprefix test-,$(TESTS))

$(SIM): $(RTL) $(TB)
	mkdir -p $(BUILD)
	iverilog -g2012 -s tb_mc6809is_conformance -o $@ $(RTL) $(TB)

$(addprefix test-,$(TESTS)): test-%: $(SIM)
	vvp $(SIM) +$*

lint:
	verilator --lint-only --Wno-fatal --top-module mc6809is $(RTL)

synth:
	yosys -Q -p 'read_verilog -sv $(RTL); synth_ecp5 -top mc6809is -noabc9; scc -expect 0; check -assert; stat'
