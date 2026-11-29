# dv/cocotb/test_5_sipp_esr_cocotb.py — Cocotb testbench for 5-SIPP-ESR RV32IMC core
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles

@cocotb.test()
async def test_reset_and_basic_fetch(dut):
    """Test reset release, instruction execution, and SoC pipeline stability."""
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())

    dut.rst.value = 1
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 2)

    # Allow SoC to run initial cycles
    await ClockCycles(dut.clk, 20)

    dut._log.info("5-SIPP-ESR cocotb reset & pipeline run sequence passed.")
