import cocotb
import logging
import random
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, FallingEdge, ReadOnly

log = logging.getLogger("output")
log.setLevel("DEBUG")

@cocotb.test()
async def test_random(dut):
    cocotb.start_soon(Clock(dut.clk_i, 5, unit="ns").start())
    seeds_in_tile = [random.randint(0, 2**16 - 1) for _ in range(400)]
    seed_data = {seed : (random.randint(0, 1279 * (2**5) - 1) |
                         (random.randint(0, 719 * (2**5) - 1) << 16) |
                         (random.randint(0, 2**24 - 1) << 31))
                        for seed in seeds_in_tile}
    input_tile = [random.sample(seeds_in_tile, 1)[0] for _ in range(64 * 64)]

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 1
    dut.prefetch_seed_v_i.value = 0
    dut.miss_data_v_i.value     = 0
    dut.lookup_seed_v_i.value   = 0

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 0
    for _ in range(600):
        await RisingEdge(dut.clk_i)
        await ReadOnly()
        if int(dut.ready_o.value):
            break

    for seed_in in input_tile:
        await FallingEdge(dut.clk_i)
        dut.prefetch_seed_v_i.value = 1
        dut.prefetch_seed_i.value   = seed_in
        dut.miss_data_v_i.value     = 0

        for _ in range(5):
            await RisingEdge(dut.clk_i)
            await ReadOnly()
            if (dut.ready_o.value):
                break
            elif (dut.miss_req_o.value):
                for _ in range(random.randint(2, 6)):
                    await FallingEdge(dut.clk_i)
                dut.miss_data_v_i.value = 1
                dut.miss_data_i.value = seed_data[seed_in]


    await FallingEdge(dut.clk_i)
    await FallingEdge(dut.clk_i)
    dut.prefetch_seed_v_i.value = 0
    dut.miss_data_v_i.value     = 0
    dut.lookup_seed_v_i.value   = 0

    for i, seed_in in enumerate(input_tile):
        await RisingEdge(dut.clk_i)
        await ReadOnly()
        assert dut.ready_o.value

        if (i > 1):
            data_out = (int(dut.lookup_data_o.value) >> 16)
            assert (data_out >> 31) & 1
            assert ((data_out & (2 ** 31 - 1)) | (((data_out >> 32) & (2 ** 24 - 1)) << 31)) == seed_data[input_tile[i-2]]

        await FallingEdge(dut.clk_i)
        dut.lookup_seed_v_i.value   = 1
        dut.lookup_seed_i.value     = seed_in

    await RisingEdge(dut.clk_i)
    await ReadOnly()
    assert dut.ready_o.value
    data_out = (int(dut.lookup_data_o.value) >> 16)
    assert (data_out >> 31) & 1
    assert ((data_out & (2 ** 31 - 1)) | (((data_out >> 32) & (2 ** 24 - 1)) << 31)) == seed_data[input_tile[64*64-2]]

    await FallingEdge(dut.clk_i)
    dut.lookup_seed_v_i.value   = 0

    await RisingEdge(dut.clk_i)
    await ReadOnly()
    assert dut.ready_o.value
    data_out = (int(dut.lookup_data_o.value) >> 16)
    assert (data_out >> 31) & 1
    assert ((data_out & (2 ** 31 - 1)) | (((data_out >> 32) & (2 ** 24 - 1)) << 31)) == seed_data[input_tile[64*64-1]]

@cocotb.test()
async def test_missing(dut):
    cocotb.start_soon(Clock(dut.clk_i, 5, unit="ns").start())

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 1
    dut.prefetch_seed_v_i.value = 0
    dut.miss_data_v_i.value     = 0
    dut.lookup_seed_v_i.value   = 0

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 0

    await FallingEdge(dut.clk_i)
    dut.lookup_seed_v_i.value   = 1
    dut.lookup_seed_i.value     = 0

    for _ in range(600):
        await RisingEdge(dut.clk_i)
        await ReadOnly()
        if dut.ready_o.value:
            break

    await RisingEdge(dut.clk_i)
    await ReadOnly()
    assert (int(dut.lookup_data_o.value) >> 47) & 1 == 0

    await RisingEdge(dut.clk_i)
    await ReadOnly()
    assert (int(dut.lookup_data_o.value) >> 47) & 1 == 0

@cocotb.test()
async def test_overflow(dut):
    cocotb.start_soon(Clock(dut.clk_i, 5, unit="ns").start())

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 1
    dut.prefetch_seed_v_i.value = 0
    dut.miss_data_v_i.value     = 0
    dut.lookup_seed_v_i.value   = 0

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 0
    for _ in range(600):
        await RisingEdge(dut.clk_i)
        await ReadOnly()
        if int(dut.ready_o.value):
            break

    seeds_in_tile = [((i << 9) | i)  for i in range(21)]
    seed_data = {seed : (seed |
                         (seed << 16) |
                         (seed << 32))
                        for seed in seeds_in_tile}
    input_tile = seeds_in_tile

    for i, seed_in in enumerate(input_tile):
        await FallingEdge(dut.clk_i)
        dut.prefetch_seed_v_i.value = 1
        dut.prefetch_seed_i.value   = seed_in
        dut.miss_data_v_i.value     = 0

        for _ in range(5):
            await RisingEdge(dut.clk_i)
            await ReadOnly()
            if (dut.ready_o.value):
                break
            elif (dut.miss_req_o.value):
                for _ in range(random.randint(2, 6)):
                    await FallingEdge(dut.clk_i)
                dut.miss_data_v_i.value = 1
                dut.miss_data_i.value = seed_data[seed_in]

    await FallingEdge(dut.clk_i)
    dut.prefetch_seed_v_i.value = 0
    dut.miss_data_v_i.value     = 0
    dut.lookup_seed_v_i.value   = 0
