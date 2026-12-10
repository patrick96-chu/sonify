import cocotb
import logging
import random
from collections import deque
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly

log = logging.getLogger("output")
log.setLevel("DEBUG")

NUM_FRAMES = 2
ACK_LATENCY = 6
STALL_PROB = 0.2


@cocotb.test()
async def test_simple(dut):
    cocotb.start_soon(Clock(dut.clk_i, 10, unit="ns").start())

    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 1
    dut.fifo_rst_busy_i.value = 0
    dut.animation_start_i.value = 0
    dut.animation_display_input_i.value = 0 # 1 to test display first frame (test will timeout intentionally)
    dut.memreq_busy_i.value = 0
    dut.memreq_ack_i.value = 0
    dut.destid_r_prog_empty_i.value = 0
    dut.intpol_w_prog_full_i.value = 0
    dut.new_tile_r_i.value = 0
    dut.sddata_r_req_empty_i.value = 1
    dut.seedid_w_prog_full_i.value = 0
    dut.pixrgb_w_prog_full_i.value = 0
    dut.pixrgb_r_prog_empty_i.value = 0

    await ClockCycles(dut.clk_i, 3)
    await FallingEdge(dut.clk_i)
    dut.rst_i.value = 0

    # accepted request gets always gets returned ACK_LATENCY clocks later
    mem_ack_pipe = deque([False] * ACK_LATENCY)

    # interpolation fifos
    destid_r_rd_cnt = 0
    intpol_w_rd_cnt = 0
    intpol_w_half_word = 0

    destid_r_send_cnt = 0
    intpol_w_recv_cnt = 0

    # jfa, only simulate one seed cache miss
    tile_active = False
    # miss_done = False
    # miss_pulse = False
    seedid_r_w_cnt = 0
    seedid_w_send_cnt = 0
    pixrgb_w_send_cnt = 0
    tile_cnt = 0
    # miss_cnt = 0
    frame_cnt = 0
    pixrgb_r_wr_cnt = 0

    for cycle in range(2000000):
        await FallingEdge(dut.clk_i)

        # inputs
        dut.animation_start_i.value = int(cycle == 0)
        busy = random.random() < STALL_PROB
        dut.memreq_busy_i.value = int(busy)
        dut.memreq_ack_i.value = int(mem_ack_pipe.popleft())

        dut.destid_r_prog_empty_i.value = int(destid_r_rd_cnt <= 512)
        dut.intpol_w_prog_full_i.value = int(intpol_w_rd_cnt >= 320)
        dut.new_tile_r_i.value = int(not tile_active)
        # dut.sddata_r_req_i.value = int(miss_pulse)
        # miss_pulse = False

        # assume jfa pipe immediately finishes processing
        tile_ready = tile_active and seedid_r_w_cnt == 576 # and miss_done
        dut.seedid_w_prog_full_i.value = int(tile_ready and seedid_w_send_cnt == 0)
        dut.pixrgb_w_prog_full_i.value = int(tile_ready and pixrgb_w_send_cnt == 0)

        dut.pixrgb_r_prog_empty_i.value = int(pixrgb_r_wr_cnt <= 224)

        await ReadOnly()

        accepted = bool(dut.memreq_en_o.value) and not busy
        mem_ack_pipe.append(accepted)
        assert not dut.error_o.value, f"error_o"

        # interpolator consume if intpol_w has room
        if dut.destid_r_wr_en_o.value:
            destid_r_send_cnt += 1
            destid_r_rd_cnt += 8
        if dut.intpol_w_rd_en_o.value:
            assert intpol_w_rd_cnt > 0, "intpol_w underflow"
            intpol_w_recv_cnt += 1
            intpol_w_rd_cnt -= 1
        if destid_r_rd_cnt > 0 and intpol_w_rd_cnt < 512:
            destid_r_rd_cnt -= 1
            intpol_w_half_word ^= 1
            if not intpol_w_half_word:
                intpol_w_rd_cnt += 1
        assert destid_r_rd_cnt <= 4096, "destid_r overflow"

        # jfa immediately finishes tile after reading, request miss once
        if dut.new_tile_v_o.value:
            assert not tile_active, "already processing tile"
            tile_active = True
            seedid_r_w_cnt = 0
            seedid_w_send_cnt = 0
            pixrgb_w_send_cnt = 0
            # miss_pos = random.randint(100, 400)
            # miss_done = False
        if dut.seedid_r_align_wr_en_o.value:
            assert tile_active and seedid_r_w_cnt < 576, "unexpected extra seedid_r_align word"
            seedid_r_w_cnt += 1
            # technically wrong timing of miss request (maybe for previously fetched tile)
            # if seedid_r_w_cnt == miss_pos:
                # miss_pulse = True
        # if dut.sddata_r_data_v_o.value:
        #     assert tile_active and not miss_done, "unexpected extra miss data response"
        #     miss_done = True
        #     miss_cnt += 1

        # jfa write side
        if dut.seedid_w_rd_en_o.value:
            assert tile_ready and seedid_w_send_cnt < 350, "seedid_w FIFO underflow"
            seedid_w_send_cnt += 1
        if dut.pixrgb_w_rd_en_o.value:
            assert tile_ready and pixrgb_w_send_cnt < 500, "pixrgb_w FIFO underflow"
            pixrgb_w_send_cnt += 1
        if tile_active and seedid_w_send_cnt == 350 and pixrgb_w_send_cnt == 500:
            tile_active = False
            tile_cnt += 1

        # hdmi (74.25 MHz) consumes 5 rgbs every 7 mem (100 MHz) clks
        if dut.pixrgb_r_wr_en_o.value:
            pixrgb_r_wr_cnt += 1
        assert pixrgb_r_wr_cnt <= 512, "pixrgb_r overflow"
        if pixrgb_r_wr_cnt and cycle % 7 == 0:
            pixrgb_r_wr_cnt -= 1

        if dut.animation_new_frame_o.value:
            # all frame operations must have been done before new frame asserts
            assert (destid_r_send_cnt, intpol_w_recv_cnt, tile_cnt) == (7200, 28800, 390)
            # assert (destid_r_send_cnt, intpol_w_recv_cnt, tile_cnt, miss_cnt) == (7200, 28800, 390, 390)
            assert not any(mem_ack_pipe), "illegal memory requests on frame swap"
            log.info(f"completed frame {frame_cnt} at cycle {cycle}")
            frame_cnt += 1
            destid_r_send_cnt = 0
            intpol_w_recv_cnt = 0
            tile_cnt = 0
            # miss_cnt = 0
            if frame_cnt == NUM_FRAMES:
                await FallingEdge(dut.clk_i)
                return

    assert False, f"timeout while processing: frame:{frame_cnt}, tile:{tile_cnt}"
