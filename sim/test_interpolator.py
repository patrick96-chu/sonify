import cocotb
import os
import random
import sys
from collections import deque
from pathlib import Path
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly
from cocotb_tools.runner import get_runner
test_file = os.path.basename(__file__).replace(".py", "")

# (w, h, steps): small ones for speed, then full scale
PARAMS = [(20, 12, 8), (24, 10, 16), (320, 180, 128)]

class Model:
    def __init__(self, dut):
        self.w = int(dut.WIDTH.value)
        self.h = int(dut.HEIGHT.value)
        self.steps = int(dut.STEPS.value)
        self.s_w = self.steps.bit_length() - 1

    def position(self, p, dest, frame):
        col, row = p % self.w, p // self.w
        dx, dy = dest % self.w, dest // self.w
        x = ((col * (self.steps - frame) + dx * frame) << 7) >> self.s_w
        y = ((row * (self.steps - frame) + dy * frame) << 7) >> self.s_w
        return (y << 16) | x

def dests(rng, model):
    d = list(range(model.w * model.h))
    rng.shuffle(d)
    return d

async def reset(dut):
    dut.rst.value = 0
    dut.start_anim.value = 0
    dut.start_frame.value = 0
    dut.d_out.value = 0
    dut.empty.value = 1
    dut.full.value = 0
    await ClockCycles(dut.clk, 1)
    dut.rst.value = 1
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 5)

async def run(dut, rng, model, frame_dests, frame, e_rate, f_rate):
    dq = deque(frame_dests)
    expected = deque()
    p = 0
    checked = 0
    cycle = 0
    while dq or expected:
        await FallingEdge(dut.clk)
        cycle += 1
        has = bool(dq) and rng.random() >= e_rate
        dut.empty.value = int(not has)
        dut.d_out.value = dq[0] if has else rng.getrandbits(16)
        dut.full.value = int(rng.random() < f_rate)
        await ReadOnly()
        if int(dut.rd_en.value):
            assert has, "fifo empty on read"
            expected.append(model.position(p, dq.popleft(), frame))
            p += 1
        if int(dut.wr_en.value):
            assert not int(dut.full.value), "fifo write on full"
            assert expected, "extra output"
            res = int(dut.d_in.value)
            exp = expected.popleft()
            assert res == exp, f"frame: {frame}, seed: {checked} -- ({res >> 16}, {res & 0xFFFF}) vs expected ({exp >> 16}, {exp & 0xFFFF})"
            checked += 1
    for _ in range(5):
        await FallingEdge(dut.clk)
        dut.empty.value = 1
        dut.full.value = 0
        await ReadOnly()
        assert not int(dut.wr_en.value), "extra output"
    return checked

@cocotb.test()
async def test_first_frame(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)
    model = Model(dut)
    rng = random.Random(1434)
    await FallingEdge(dut.clk)
    dut.empty.value = 1
    dut.start_anim.value = 1
    await FallingEdge(dut.clk)
    dut.start_anim.value = 0
    assert not int(dut.last_frame.value), "frame 0 not last"
    checked = await run(dut, rng, model, dests(rng, model), 0, 0, 0)
    assert checked == model.w * model.h

@cocotb.test()
async def test_last_frame(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)
    model = Model(dut)
    rng = random.Random(0x1434)
    await FallingEdge(dut.clk)
    dut.empty.value = 1
    dut.start_anim.value = 1
    await FallingEdge(dut.clk)
    dut.start_anim.value = 0
    for f in range(1, model.steps + 1):
        assert not int(dut.last_frame.value), f"last frame too early"
        await FallingEdge(dut.clk)
        dut.empty.value = 1
        dut.start_frame.value = 1
        await FallingEdge(dut.clk)
        dut.start_frame.value = 0
    assert int(dut.last_frame.value)
    for _ in range(2):
        checked = await run(dut, rng, model, dests(rng, model), model.steps, 0.1, 0.1)
        assert checked == model.w * model.h
        await FallingEdge(dut.clk)
        dut.empty.value = 1
        dut.start_frame.value = 1
        await FallingEdge(dut.clk)
        dut.start_frame.value = 0
        assert int(dut.last_frame.value), "should stay on last frame"

@cocotb.test()
async def test_frames(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)
    model = Model(dut)
    rng = random.Random(1434)
    frames = [0, 1, model.steps // 2, model.steps - 1] if model.w * model.h > 1000 else list(range(model.steps + 1))
    rates = [(0, 0), (0.335, 0.335), (0.1434, 0.67), (0.67, 0.1434)]
    await FallingEdge(dut.clk)
    dut.empty.value = 1
    dut.start_anim.value = 1
    await FallingEdge(dut.clk)
    dut.start_anim.value = 0
    frame = 0
    for i, f in enumerate(frames):
        while frame < f:
            await FallingEdge(dut.clk)
            dut.empty.value = 1
            dut.start_frame.value = 1
            await FallingEdge(dut.clk)
            dut.start_frame.value = 0
            frame += 1
        e_rate, f_rate = rates[i % len(rates)]
        checked = await run(dut, rng, model, dests(rng, model), f, e_rate, f_rate)
        assert checked == model.w * model.h

def is_runner():
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "interpolator.sv"]
    sources += [proj_path / "hdl" / "evt_counter.sv"]
    build_test_args = ["-Wall"]
    hdl_toplevel = "interpolator"
    sys.path.append(str(proj_path / "sim"))
    runner = get_runner(sim)
    for width, height, steps in PARAMS:
        build_dir = proj_path / "sim" / "sim_build"
        parameters = {"WIDTH": width, "HEIGHT": height, "STEPS": steps}
        runner.build(
            sources=sources,
            hdl_toplevel=hdl_toplevel,
            always=True,
            build_args=build_test_args,
            parameters=parameters,
            timescale=('1ns', '1ps'),
            waves=True,
            build_dir=build_dir
        )
        run_test_args = []
        runner.test(
            hdl_toplevel=hdl_toplevel,
            test_module=test_file,
            test_args=run_test_args,
            waves=True,
            build_dir=build_dir
        )

if __name__ == "__main__":
    is_runner()
