import cocotb
import logging
import random
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, FallingEdge, ReadOnly

log = logging.getLogger("output")
log.setLevel("DEBUG")

@cocotb.test()
async def gen_waveform_no_gaps(dut):
    cocotb.start_soon(Clock(dut.clk_i, 1, unit="ns").start())
    await RisingEdge(dut.clk_i)
    dut.new_pass_i.value = 1
    dut.step_size_i.value = 3 #0, 1, 3
    dut.offset_x_i.value = 0
    dut.offset_y_i.value = 0
    for dr in range(64):
        for dc in range(64):
            await RisingEdge(dut.clk_i)
            dut.new_pass_i.value = 0
            dut.offset_x_i.value = 0x2AA
            dut.offset_y_i.value = 0x2AA

            dut.seed_data_v_i.value = 1
            dut.seed_data_i.value = ((dr << 16) + dc) + (1 << 47)

    await RisingEdge(dut.clk_i)
    dut.seed_data_v_i.value = 0

    await ClockCycles(dut.clk_i, 5)
    dut.new_pass_i.value = 1
    dut.step_size_i.value = 1 #0, 1, 3
    dut.offset_x_i.value = 0
    dut.offset_y_i.value = 0
    for dr in range(56):
        for dc in range(56):
            await RisingEdge(dut.clk_i)
            dut.new_pass_i.value = 0
            dut.offset_x_i.value = 0x2AA
            dut.offset_y_i.value = 0x2AA

            dut.seed_data_v_i.value = 1
            dut.seed_data_i.value = ((dr << 8) + dc) + (1 << 47)

    await RisingEdge(dut.clk_i)
    dut.seed_data_v_i.value = 0

    await ClockCycles(dut.clk_i, 5)

    dut.new_pass_i.value = 1
    dut.offset_x_i.value = 0
    dut.offset_y_i.value = 0
    dut.step_size_i.value = 0 #0, 1, 3
    for dr in range(52):
        for dc in range(52):
            await RisingEdge(dut.clk_i)
            dut.new_pass_i.value = 0
            dut.offset_x_i.value = 0x2AA
            dut.offset_y_i.value = 0x2AA

            dut.seed_data_v_i.value = 1
            dut.seed_data_i.value = ((dr << 8) + dc) + (1 << 47)

    await RisingEdge(dut.clk_i)
    dut.seed_data_v_i.value = 0

    await ClockCycles(dut.clk_i, 5)

# @cocotb.test()
# async def gen_waveform_random_gaps(dut):
#     cocotb.start_soon(Clock(dut.clk_i, 1, unit="ns").start())
#     await RisingEdge(dut.clk_i)
#     dut.rst_i.value = 1
#     await ClockCycles(dut.clk_i, 3)
#     dut.rst_i.value = 0
#     dut.new_pass_i.value = 1
#     dut.step_size_i.value = 3 #0, 1, 3
#     dr = 0
#     dc = 0
#     while True:
#         await RisingEdge(dut.clk_i)
#         dut.new_pass_i.value = 0
#         if random.random() < 0.95:
#             dut.seed_data_v_i.value = 1
#             dut.seed_data_i.value = ((dr << 8) + dc) + (1 << 47)
#             dc = dc + 1
#             if dc == 64:
#                 dc = 0
#                 dr += 1
#                 if dr == 64:
#                     break
#         else:
#             dut.seed_data_v_i.value = 0

#     await RisingEdge(dut.clk_i)
#     dut.seed_data_v_i.value = 0

#     await ClockCycles(dut.clk_i, 5)
#     dut.new_pass_i.value = 1
#     dut.step_size_i.value = 1 #0, 1, 3
#     dr = 0
#     dc = 0
#     while True:
#         await RisingEdge(dut.clk_i)
#         dut.new_pass_i.value = 0
#         if random.random() < 0.95:
#             dut.seed_data_v_i.value = 1
#             dut.seed_data_i.value = ((dr << 8) + dc) + (1 << 47)
#             dc = dc + 1
#             if dc == 56:
#                 dc = 0
#                 dr += 1
#                 if dr == 56:
#                     break
#         else:
#             dut.seed_data_v_i.value = 0

#     await RisingEdge(dut.clk_i)
#     dut.seed_data_v_i.value = 0

#     await ClockCycles(dut.clk_i, 5)

#     dut.new_pass_i.value = 1
#     dut.step_size_i.value = 0 #0, 1, 3
#     dr = 0
#     dc = 0
#     while True:
#         await RisingEdge(dut.clk_i)
#         dut.new_pass_i.value = 0
#         if random.random() < 0.95:
#             dut.seed_data_v_i.value = 1
#             dut.seed_data_i.value = ((dr << 8) + dc) + (1 << 47)
#             dc = dc + 1
#             if dc == 52:
#                 dc = 0
#                 dr += 1
#                 if dr == 52:
#                     break
#         else:
#             dut.seed_data_v_i.value = 0

#     await RisingEdge(dut.clk_i)
#     dut.seed_data_v_i.value = 0

#     await ClockCycles(dut.clk_i, 5)
