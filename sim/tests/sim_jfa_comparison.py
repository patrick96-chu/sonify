import cocotb
import logging
import random
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge, FallingEdge, ReadOnly

log = logging.getLogger("output")
log.setLevel("DEBUG")

def pack_candidate(seed_id, x, y, valid=True):
    x_fp = round(x * 32)
    y_fp = round(y * 32)

    return (
        (int(valid) << 47)
        | ((y_fp & 0x7FFF) << 32)
        | ((x_fp & 0xFFFF) << 16)
        | (seed_id & 0xFFFF)
    )

def eval_candidates(center_x, center_y, candidates):
    best_distance = (1 << 34) - 1
    best_seed = None
    for candidate in candidates:
        dx = center_x * 32 - round(candidate[1] * 32)
        dy = center_y * 32 - round(candidate[2] * 32)
        dist = dx**2 + dy**2
        if dist < best_distance:
            best_distance = dist
            best_seed = candidate[0]
    return best_seed

@cocotb.test()
async def test_random(dut):
    cocotb.start_soon(Clock(dut.clk_i, 1, unit="ns").start())

    expected_seed_q6 = None
    expected_seed_q5 = None
    expected_seed_q4 = None
    expected_seed_q3 = None
    expected_seed_q2 = None
    expected_seed_q = None
    expected_seed = None

    for _ in range(100):
        await FallingEdge(dut.clk_i)
        center_x = random.randint(-3, 52)
        center_y = random.randint(-3, 52)

        dut.candidates_v_i.value = 1
        dut.center_x_i.value = center_x
        dut.center_y_i.value = center_y

        valid_candidates = []
        for i in range(9):
            candidate_seed_id = random.randint(0, 63)
            candidate_seed_x = random.uniform(max(0, center_x - 10), min(1279, center_x + 10))
            candidate_seed_y = random.uniform(max(0, center_y - 10), min(719, center_y + 10))
            candidate_valid = random.random() < 0.8

            if candidate_valid:
                valid_candidates.append((candidate_seed_id, candidate_seed_x, candidate_seed_y))
            dut.candidates_i[i].value = pack_candidate(candidate_seed_id, candidate_seed_x, candidate_seed_y, candidate_valid)

        expected_seed_q6 = expected_seed_q5
        expected_seed_q5 = expected_seed_q4
        expected_seed_q4 = expected_seed_q3
        expected_seed_q3 = expected_seed_q2
        expected_seed_q2 = expected_seed_q
        expected_seed_q = expected_seed
        expected_seed = eval_candidates(center_x, center_y, valid_candidates)

        await ReadOnly()
        received_seed = int(dut.best_seed_o.value)
        if dut.best_seed_v_o.value:
            assert received_seed == expected_seed_q6

    for _ in range(10):
        await FallingEdge(dut.clk_i)
        expected_seed_q6 = expected_seed_q5
        expected_seed_q5 = expected_seed_q4
        expected_seed_q4 = expected_seed_q3
        expected_seed_q3 = expected_seed_q2
        expected_seed_q2 = expected_seed_q
        expected_seed_q = expected_seed
        await ReadOnly()
        received_seed = dut.best_seed_o.value
        if dut.best_seed_v_o.value:
            assert received_seed == expected_seed_q6
