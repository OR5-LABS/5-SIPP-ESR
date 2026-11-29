# dv/cocotb/Makefile — cocotb + Verilator verification for 5-SIPP-ESR
TOPLEVEL_LANG = verilog
SIM ?= verilator
TOPLEVEL = five_sipp_esr_soc
MODULE = test_5_sipp_esr_cocotb
override VLT_VERSION := 5.049

ROOT := $(abspath ../..)
R := $(ROOT)/rtl
C := $(ROOT)/rtl/common

VERILOG_SOURCES = \
	$(C)/five_sipp_esr_pkg.sv \
	$(C)/five_sipp_esr_alu.sv \
	$(C)/five_sipp_esr_regfile.sv \
	$(C)/five_sipp_esr_muldiv.sv \
	$(C)/five_sipp_esr_csr.sv \
	$(C)/five_sipp_esr_rvc.sv \
	$(C)/five_sipp_esr_immgen.sv \
	$(C)/five_sipp_esr_branch.sv \
	$(C)/five_sipp_esr_decode.sv \
	$(C)/five_sipp_esr_pmp.sv \
	$(R)/five_sipp_esr_axi_lite.sv \
	$(R)/five_sipp_esr_uart.sv \
	$(R)/five_sipp_esr_debug.sv \
	$(R)/five_sipp_esr_core.sv \
	$(R)/five_sipp_esr_soc.sv

EXTRA_ARGS += -I$(C) -I$(R) \
	--timing --coverage-line \
	-Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-PINMISSING -Wno-CASEINCOMPLETE -Wno-TIMESCALEMOD

PLUSARGS += +verilator+coverage+file+$(ROOT)/sim/cov_cocotb.dat

include $(shell cocotb-config --makefiles)/Makefile.sim
