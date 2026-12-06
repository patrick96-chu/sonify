import cocotb
import logging
import random
import queue
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, FallingEdge, ReadOnly

# from model.demo.jfa import tile_step

log = logging.getLogger("output")
log.setLevel("DEBUG")

async def miss_lookup(dut, seed_data):
    while True:
        await FallingEdge(dut.clk_i)
        dut.miss_data_v_i.value = 0

        await ReadOnly()

        if dut.miss_req_o.value:
            miss_seed = int(dut.miss_seed_o.value)

            for _ in range(random.randint(2, 6)):
                await FallingEdge(dut.clk_i)

            dut.miss_data_i.value = seed_data[miss_seed]
            dut.miss_data_v_i.value = 1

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
    dut.new_tile_i.value = 0
    dut.prefetch_empty_i.value = 1
    dut.miss_data_v_i.value = 0

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 0

    cocotb.start_soon(miss_lookup(dut, seed_data))

    for t, tile in enumerate(prefetch_tiles):
        # accept new tile
        await FallingEdge(dut.clk_i)
        dut.new_tile_i.value = 1
        dut.offset_x_i.value = 50 * t
        dut.offset_y_i.value = 0

        while True:
            await ReadOnly()
            accepted = bool(dut.new_tile_r_o.value)
            await FallingEdge(dut.clk_i)
            if accepted:
                break

        dut.new_tile_i.value = 0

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
