import cocotb
import logging
import random
from collections import deque
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, FallingEdge, ReadOnly

log = logging.getLogger("output")
log.setLevel("DEBUG")

ACK_LATENCY = 10

async def mem_model(dut, seed_data):
    mem = deque()
    cycle = 0

    while True:
        await FallingEdge(dut.clk_i)

        miss_req_r = random.random() < 0.8

        miss_data_v = bool(mem) and mem[0][0] <= cycle
        miss_data_seed = mem[0][1] if miss_data_v else 0
        miss_data = seed_data[miss_data_seed] if miss_data_v else 0

        dut.miss_req_r_i.value = int(miss_req_r)
        dut.miss_data_v_i.value = int(miss_data_v)
        dut.miss_data_seed_i.value = miss_data_seed
        dut.miss_data_i.value = miss_data

        await ReadOnly()

        miss_req_a = dut.miss_req_v_o.value and miss_req_r
        miss_data_a = miss_data_v and dut.miss_data_r_o.value

        if miss_req_a:
            mem.append((cycle + ACK_LATENCY, int(dut.miss_seed_o.value)))

        if miss_data_a:
            mem.popleft()

        cycle += 1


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
    dut.miss_req_r_i.value      = 0
    dut.miss_data_v_i.value     = 0
    dut.lookup_seed_v_i.value   = 0

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 0
    for _ in range(600):
        await RisingEdge(dut.clk_i)
        await ReadOnly()
        if int(dut.ready_o.value):
            break

    cocotb.start_soon(mem_model(dut, seed_data))

    for seed_in in input_tile:
        await FallingEdge(dut.clk_i)
        dut.prefetch_seed_v_i.value = 1
        dut.prefetch_seed_i.value   = seed_in

        for _ in range(500):
            await ReadOnly()
            ready = dut.ready_o.value
            if (ready):
                break
            await FallingEdge(dut.clk_i)
        else:
            assert False, "timed out waiting for ready_o"

    await FallingEdge(dut.clk_i)
    dut.prefetch_seed_v_i.value = 0
    for _ in range(500):
        await RisingEdge(dut.clk_i)
        await ReadOnly()
        if (dut.idle_o.value):
            break
    else:
        assert False, "timed out waiting for idle_o"

    await FallingEdge(dut.clk_i)
    dut.prefetch_seed_v_i.value = 0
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

# @cocotb.test()
# async def test_missing(dut):
#     cocotb.start_soon(Clock(dut.clk_i, 5, unit="ns").start())

#     await FallingEdge(dut.clk_i)
#     dut.rst_i.value = 1
#     dut.prefetch_seed_v_i.value = 0
#     dut.miss_data_v_i.value     = 0
#     dut.lookup_seed_v_i.value   = 0

#     await FallingEdge(dut.clk_i)
#     dut.rst_i.value = 0

#     for _ in range(600):
#         await RisingEdge(dut.clk_i)
#         await ReadOnly()
#         if dut.idle_o.value:
#             break

#     await FallingEdge(dut.clk_i)
#     dut.lookup_seed_v_i.value   = 1
#     dut.lookup_seed_i.value     = 0

#     await RisingEdge(dut.clk_i)
#     await ReadOnly()
#     assert (int(dut.lookup_data_o.value) >> 47) & 1 == 0

#     await RisingEdge(dut.clk_i)
#     await ReadOnly()
#     assert (int(dut.lookup_data_o.value) >> 47) & 1 == 0

# @cocotb.test()
# async def test_overflow(dut):
#     cocotb.start_soon(Clock(dut.clk_i, 5, unit="ns").start())

#     await FallingEdge(dut.clk_i)
#     dut.rst_i.value = 1
#     dut.prefetch_seed_v_i.value = 0
#     dut.miss_data_v_i.value     = 0
#     dut.lookup_seed_v_i.value   = 0

#     await FallingEdge(dut.clk_i)
#     dut.rst_i.value = 0
#     for _ in range(600):
#         await RisingEdge(dut.clk_i)
#         await ReadOnly()
#         if int(dut.ready_o.value):
#             break

#     seeds_in_tile = [((i << 9) | i)  for i in range(21)]
#     seed_data = {seed : (seed |
#                          (seed << 16) |
#                          (seed << 32))
#                         for seed in seeds_in_tile}
#     input_tile = seeds_in_tile

#     for i, seed_in in enumerate(input_tile):
#         await FallingEdge(dut.clk_i)
#         dut.prefetch_seed_v_i.value = 1
#         dut.prefetch_seed_i.value   = seed_in
#         dut.miss_data_v_i.value     = 0

#         for _ in range(5):
#             await RisingEdge(dut.clk_i)
#             await ReadOnly()
#             if (dut.ready_o.value):
#                 break
#             elif (dut.miss_req_o.value):
#                 for _ in range(random.randint(2, 6)):
#                     await FallingEdge(dut.clk_i)
#                 dut.miss_data_v_i.value = 1
#                 dut.miss_data_i.value = seed_data[seed_in]

#     await FallingEdge(dut.clk_i)
#     dut.prefetch_seed_v_i.value = 0
#     dut.miss_data_v_i.value     = 0
#     dut.lookup_seed_v_i.value   = 0
