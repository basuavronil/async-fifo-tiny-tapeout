# SPDX-FileCopyrightText: © 2026 Avronil
# SPDX-License-Identifier: Apache-2.0
#
# Cocotb tests for the 16 x 8-bit asynchronous FIFO.
#
#   clk        -> write clock
#   rd_clk     -> read clock (tb.v drives it onto uio_in[2])
#   ui_in      -> write data
#   uio_in[0]  -> WR_EN, uio_in[1] -> RD_EN
#   uo_out     -> read data, uio_out[3] -> EMPTY, uio_out[4] -> FULL
#
# Stimulus is applied, and outputs sampled, on the falling edge of the
# relevant clock so the gate-level sim (unit delays + clock-tree buffers)
# never races the capturing rising edge.

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer

DEPTH = 16
WR_EN = 1 << 0
RD_EN = 1 << 1


class Ctrl:
    """Tracks the two enable bits of uio_in, which are driven from two
    different clock domains."""

    def __init__(self, dut):
        self.dut = dut
        self.wr = 0
        self.rd = 0

    def set(self, wr=None, rd=None):
        if wr is not None:
            self.wr = wr
        if rd is not None:
            self.rd = rd
        self.dut.uio_in.value = (WR_EN if self.wr else 0) | (RD_EN if self.rd else 0)


def empty(dut):
    return (int(dut.uio_out.value) >> 3) & 1


def full(dut):
    return (int(dut.uio_out.value) >> 4) & 1


async def start(dut, wr_period_ns, rd_period_ns):
    cocotb.start_soon(Clock(dut.clk, wr_period_ns, unit="ns").start())
    # Offset the read clock so the two edges are not aligned
    dut.rd_clk.value = 0
    await Timer(rd_period_ns // 3 + 7, unit="ns")
    cocotb.start_soon(Clock(dut.rd_clk, rd_period_ns, unit="ns").start())

    ctrl = Ctrl(dut)
    dut.ena.value = 1
    dut.ui_in.value = 0
    ctrl.set(wr=0, rd=0)
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    await ClockCycles(dut.rd_clk, 5)
    dut.rst_n.value = 1
    # Let both reset synchronizers release
    await ClockCycles(dut.clk, 4)
    await ClockCycles(dut.rd_clk, 4)
    await FallingEdge(dut.clk)
    return ctrl


async def write_byte(dut, ctrl, value):
    """Write one byte (caller ensures not full). Returns at a falling clk edge."""
    dut.ui_in.value = value
    ctrl.set(wr=1)
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    ctrl.set(wr=0)


async def read_byte(dut, ctrl):
    """Read one byte (caller ensures not empty). Returns at a falling rd_clk edge."""
    await FallingEdge(dut.rd_clk)
    ctrl.set(rd=1)
    await RisingEdge(dut.rd_clk)
    await FallingEdge(dut.rd_clk)
    ctrl.set(rd=0)
    return int(dut.uo_out.value)


async def wait_flag(dut, clk, flag_fn, value, max_cycles=20):
    for _ in range(max_cycles):
        await FallingEdge(clk)
        if flag_fn(dut) == value:
            return
    raise AssertionError(f"{flag_fn.__name__} did not become {value} within {max_cycles} cycles")


@cocotb.test(timeout_time=2, timeout_unit="ms")
async def test_fill_and_drain(dut):
    """Reset state, fill to 16, overflow protection, drain in order, underflow protection."""
    ctrl = await start(dut, wr_period_ns=100, rd_period_ns=130)

    assert empty(dut) == 1, "EMPTY must be set after reset"
    assert full(dut) == 0, "FULL must be clear after reset"
    assert int(dut.uo_out.value) == 0, "DATA_OUT must be 0 after reset"
    assert int(dut.uio_oe.value) == 0b0001_1000, "only uio[3] and uio[4] are outputs"
    dut._log.info("Reset test PASSED")

    # Fill
    data = [0x10 + i * 7 for i in range(DEPTH)]
    for i, v in enumerate(data):
        assert full(dut) == 0, f"FULL asserted early after {i} writes"
        await write_byte(dut, ctrl, v)
    assert full(dut) == 1, "FULL must be set after 16 writes"
    dut._log.info("FIFO full test PASSED")

    # Write while full must be ignored
    await write_byte(dut, ctrl, 0xAA)
    assert full(dut) == 1

    # EMPTY deasserts once the write pointer crosses into the read domain
    await wait_flag(dut, dut.rd_clk, empty, 0)

    # Drain and check order
    for i, expected in enumerate(data):
        assert empty(dut) == 0, f"EMPTY asserted early after {i} reads"
        got = await read_byte(dut, ctrl)
        assert got == expected, f"read {i}: expected 0x{expected:02x}, got 0x{got:02x}"
    assert empty(dut) == 1, "EMPTY must be set after 16 reads"
    dut._log.info("FIFO read and ordering test PASSED")

    # Read while empty must be ignored and must not change DATA_OUT
    last = int(dut.uo_out.value)
    got = await read_byte(dut, ctrl)
    assert got == last, "DATA_OUT changed on a read from an empty FIFO"
    assert empty(dut) == 1

    # FULL deasserts once the read pointer crosses into the write domain
    await wait_flag(dut, dut.clk, full, 0)
    dut._log.info("Empty-read protection test PASSED")


async def stream(dut, wr_period_ns, rd_period_ns, count, seed):
    """Concurrent random writes and reads in both domains with a scoreboard."""
    rng = random.Random(seed)
    ctrl = await start(dut, wr_period_ns, rd_period_ns)
    expected = []
    received = []

    async def writer():
        sent = 0
        while sent < count:
            await FallingEdge(dut.clk)
            # FULL is a register: the value now is what the next rising edge uses
            if full(dut) == 0 and rng.random() < 0.7:
                v = rng.randrange(256)
                dut.ui_in.value = v
                ctrl.set(wr=1)
                expected.append(v)
                sent += 1
            else:
                ctrl.set(wr=0)
        await FallingEdge(dut.clk)
        ctrl.set(wr=0)

    async def reader():
        pending = False
        while len(received) < count:
            await FallingEdge(dut.rd_clk)
            if pending:
                received.append(int(dut.uo_out.value))
                pending = False
            if empty(dut) == 0 and rng.random() < 0.6:
                ctrl.set(rd=1)
                pending = True
            else:
                ctrl.set(rd=0)
        ctrl.set(rd=0)

    w = cocotb.start_soon(writer())
    r = cocotb.start_soon(reader())
    await w
    await r

    assert received == expected, (
        f"stream mismatch (wr {wr_period_ns}ns / rd {rd_period_ns}ns): "
        f"first diff at index {next(i for i, (a, b) in enumerate(zip(received, expected)) if a != b)}"
    )
    await wait_flag(dut, dut.rd_clk, empty, 1)
    dut._log.info(f"Stream test PASSED: {count} bytes, wr {wr_period_ns}ns / rd {rd_period_ns}ns")


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_stream_fast_write(dut):
    """Write clock faster than read clock: FIFO repeatedly fills up."""
    await stream(dut, wr_period_ns=100, rd_period_ns=170, count=120, seed=1)


@cocotb.test(timeout_time=5, timeout_unit="ms")
async def test_stream_fast_read(dut):
    """Read clock faster than write clock: FIFO repeatedly runs empty."""
    await stream(dut, wr_period_ns=150, rd_period_ns=90, count=120, seed=2)
