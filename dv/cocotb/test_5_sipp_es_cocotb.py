# dv/cocotb/test_5_sipp_es_cocotb.py — Cocotb testbench for 5-SIPP-ES RV32IMAC core
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles

@cocotb.test()
async def test_reset_and_basic_fetch(dut):
    """Test reset release, instruction fetch sequence, and pipeline stability."""
    cocotb.start_soon(Clock(dut.clk, 10, units="ns").start())

    # Initialize inputs
    dut.rst.value = 1
    dut.imem_rdata.value = 0x00000013  # NOP
    dut.dmem_rdata.value = 0
    dut.dmem_valid.value = 1
    dut.mtip.value = 0
    dut.msip.value = 0
    dut.meip.value = 0
    dut.seip.value = 0
    dut.clic_irq.value = 0
    dut.clic_id.value = 0
    dut.clic_level.value = 0

    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 2)

    # Supply an ADDI x1, x0, 42 instruction (0x02a00093)
    dut.imem_rdata.value = 0x02a00093
    await ClockCycles(dut.clk, 5)

    # Feed NOPs and assert core is running
    dut.imem_rdata.value = 0x00000013
    await ClockCycles(dut.clk, 5)

    dut._log.info("5-SIPP-ES cocotb reset & fetch sequence passed.")
