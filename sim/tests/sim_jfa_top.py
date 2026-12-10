import cocotb
import logging
import random
import queue
import sys
import numpy as np
from collections import deque
from pathlib import Path
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, FallingEdge, ReadOnly

project_root = Path(__file__).resolve().parent.parent.parent
if str(project_root) not in sys.path:
    sys.path.insert(0, str(project_root))

from model.demo.jfa import tile_step

log = logging.getLogger("output")
log.setLevel("DEBUG")

ACK_LATENCY = 10
async def miss_lookup(dut, seed_data):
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

async def seed_out_monitor(dut, expect, word_offset=0):
    # expect should be a 50x50 np.ndarray of seeds
    curr_y = 0
    curr_x = 0
    start_offset = word_offset
    while True:
        await RisingEdge(dut.clk_i)
        await ReadOnly()

        if dut.seed_word_v_o.value:
            seed_word = int(dut.seed_word_o.value)
            seeds = [(seed_word >> (16 * i)) & 0xFFFF for i in range(8)]
            for i in range(start_offset, min(8, 50 - curr_x)):
                assert seeds[i] == expect[curr_y, curr_x]
                curr_x += 1

            if (curr_x == 50):
                curr_y += 1
                curr_x = 0


@cocotb.test()
async def gen_waveform(dut):
    cocotb.start_soon(Clock(dut.clk_i, 5, unit="ns").start())
    prefetch_tiles = []
    seed_data = {}
    for _ in range(3):
        seeds = [random.randint(0, 2**16 - 1) for _ in range(400)]
        for seed in seeds:
            seed_data[seed] = (random.randint(0, 1279 * (2**5) - 1) |
                            (random.randint(0, 719 * (2**5) - 1) << 16) |
                            (random.randint(0, 2**24 - 1) << 31))

        prefetch_tile = queue.Queue()
        for _ in range(64 * 64):
            prefetch_tile.put(random.sample(seeds, 1)[0])

        prefetch_tiles.append(prefetch_tile)

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 1
    dut.new_tile_v_i.value = 0
    dut.prefetch_empty_i.value = 1
    dut.miss_data_v_i.value = 0
    dut.seed_word_empty_i.value = 1
    dut.rgb_word_empty_i.value = 1

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 0

    cocotb.start_soon(miss_lookup(dut, seed_data))

    for t, tile in enumerate(prefetch_tiles):
        # accept new tile
        await FallingEdge(dut.clk_i)
        dut.new_tile_v_i.value = 1
        dut.offset_x_i.value = 50 * t
        dut.offset_y_i.value = 0

        while True:
            await ReadOnly()
            accepted = bool(dut.new_tile_r_o.value)
            await FallingEdge(dut.clk_i)
            if accepted:
                break

        dut.new_tile_v_i.value = 0

        # present prefetch seed 1
        await FallingEdge(dut.clk_i)
        dut.prefetch_empty_i.value  = 0
        dut.prefetch_dout_i.value   =  tile.get()

        while True:
            await ReadOnly()
            prefetch_a = dut.prefetch_rd_en_o.value
            await FallingEdge(dut.clk_i)

            if (prefetch_a):
                if not tile.empty():
                    dut.prefetch_dout_i.value   = tile.get()
                else:
                    dut.prefetch_empty_i.value  = 1
                    break

    await ClockCycles(dut.clk_i, 20000)

@cocotb.test()
async def test_tile_correctness(dut):
    cocotb.start_soon(Clock(dut.clk_i, 5, unit="ns").start())
    seeds = [i for i in range(400)]

    prefetch_tile = queue.Queue()
    tile_array = np.zeros((64, 64), dtype=np.int32)
    for y in range(64):
        for x in range(64):
            s = random.sample(seeds, 1)[0]
            prefetch_tile.put(s)
            tile_array[(y, x)] = s

    seed_data = {}
    seed_loc = []

    for seed in seeds:
        x = random.randint(0, 1279 * (2**5) - 1)
        y = random.randint(0, 719 * (2**5) - 1)
        seed_data[seed] = (x |
                        (y << 16) |
                        (random.randint(0, 2**24 - 1) << 31))

        seed_loc.append([y / 32, x / 32])

    seed_loc = np.asarray(seed_loc, dtype=np.float64)
    expect_after_4, _, _ = tile_step(tile_array, (-7, -7), seed_loc, 4)
    expect_after_2, _, _ = tile_step(expect_after_4, (-3, -3), seed_loc, 2)
    expect_after_1, _, _ = tile_step(expect_after_2, (-1, -1), seed_loc, 1)

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 1
    dut.new_tile_v_i.value = 0
    dut.prefetch_empty_i.value = 1
    dut.miss_data_v_i.value = 0
    dut.seed_word_empty_i.value = 1
    dut.rgb_word_empty_i.value = 1

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 0

    cocotb.start_soon(miss_lookup(dut, seed_data))
    cocotb.start_soon(seed_out_monitor(dut, expect_after_1))

    # accept new tile
    await FallingEdge(dut.clk_i)
    dut.new_tile_v_i.value = 1
    dut.offset_x_i.value = 0
    dut.offset_y_i.value = 0

    while True:
        await ReadOnly()
        accepted = bool(dut.new_tile_r_o.value)
        await FallingEdge(dut.clk_i)
        if accepted:
            break

    dut.new_tile_v_i.value = 0

    # present prefetch seed 1
    await FallingEdge(dut.clk_i)
    dut.prefetch_empty_i.value  = 0
    dut.prefetch_dout_i.value   =  prefetch_tile.get()

    while True:
        await ReadOnly()
        prefetch_a = dut.prefetch_rd_en_o.value
        await FallingEdge(dut.clk_i)

        if (prefetch_a):
            if not prefetch_tile.empty():
                dut.prefetch_dout_i.value   = prefetch_tile.get()
            else:
                dut.prefetch_empty_i.value  = 1
                break

    await ClockCycles(dut.clk_i, 20000)
