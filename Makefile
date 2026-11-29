# Makefile -- top-level entry point for 5-SIPP-ESR workflows

.PHONY: all sim cosim rvfi debug trigger priv axi ecc rtos arch fpga isa test bench coremark dhrystone clean help formal cocotb rand-cosim coverage

all: sim

sim:
	./build.sh sim

bench: coremark dhrystone

coremark:
	cd coremark && ./run_coremark.sh

dhrystone:
	cd dhrystone && ./run_dhrystone.sh

cosim:
	./build.sh cosim

rvfi:
	./build.sh rvfi

debug:
	./build.sh debug

trigger:
	./build.sh trigger

priv:
	./build.sh priv

axi:
	./build.sh axi

ecc:
	./build.sh ecc

rtos:
	./build.sh rtos

fpga:
	./build.sh fpga

arch:
	./build.sh arch

isa:
	./run_isa.sh

test:
	./run_tests.sh

clean:
	./build.sh clean
	rm -rf sim/ build/ arch-test/build

help:
	@echo "5-SIPP-ESR Build & Test Targets:"
	@echo "  make              compile RTL & run self-checking smoke test via Verilator"
	@echo "  make sim          compile and run smoke test"
	@echo "  make bench        run CoreMark and Dhrystone 2.1 benchmarks"
	@echo "  make coremark     run CoreMark benchmark"
	@echo "  make dhrystone    run Dhrystone 2.1 benchmark"
	@echo "  make cosim        lock-step co-simulation against golden Python model"
	@echo "  make rvfi         check RISC-V Formal Interface invariants on retirement"
	@echo "  make debug        test JTAG Debug Module"
	@echo "  make trigger      verify Sdtrig hardware breakpoints and watchpoints"
	@echo "  make priv         run SECURE config tests (M/U privilege, PMP, Smepmp MML)"
	@echo "  make axi          test AXI4-Lite master bridge (Icarus)"
	@echo "  make ecc          unit-test standalone SECDED ECC register file (Icarus)"
	@echo "  make rtos         run preemptive FreeRTOS multitasking test (Icarus)"
	@echo "  make arch         run official riscv-arch-test I/M/C/privilege/Zifencei suites"
	@echo "  make fpga         simulate FPGA SoC (UART banner + LED blink)"
	@echo "  make isa          run official riscv-tests ISA suites"
	@echo "  make test         run all regression entries against tests/expected.txt"
	@echo "  make clean        clean simulation artifacts and build directories"

formal:
	chmod +x formal/run_formal.sh && ./formal/run_formal.sh

cocotb:
	mkdir -p sim
	$(MAKE) -C dv/cocotb VLT_VERSION=5.049

rand-cosim:
	python3 dv/riscv_dv/gen_and_cosim.py --seeds 5

coverage:
	./tests/run_coverage.sh

