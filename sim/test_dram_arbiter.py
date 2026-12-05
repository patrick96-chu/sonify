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

DEPTH = 16
NS = [1, 3]

def merge(cur, data, bits):
    for b in range(16):
        if (bits >> b) & 1:
            mask = 0xFF << (8 * b)
            cur = (cur & ~mask) | (data & mask)
    return cur

class Memory:
    def __init__(self, rng, delay):
        self.rng = rng
        self.delay = delay
        self.data = {}
        self.queue = deque()

    def accept(self, cycle, we, addr, data, bits):
        due = cycle + self.rng.randint(1, self.delay)
        if self.queue:
            due = max(due, self.queue[-1][0])
        if we:
            self.data[addr] = merge(self.data.get(addr, 0), data, bits)
            self.queue.append((due, self.rng.getrandbits(128)))
        else:
            self.queue.append((due, self.data.get(addr, 0)))

    def respond(self, cycle):
        if self.queue and self.queue[0][0] <= cycle:
            return 1, self.queue.popleft()[1]
        return 0, self.rng.getrandbits(128)

class Model:
    def __init__(self):
        self.mem = {}
        self.expected = deque()
        self.order = []

    def accept(self, c, we, addr, data, bits):
        self.order.append(c)
        if we:
            self.mem[addr] = merge(self.mem.get(addr, 0), data, bits)
            self.expected.append((c, None))
        else:
            self.expected.append((c, self.mem.get(addr, 0)))

def drive(dut, reqs):
    en = 0
    we = 0
    for c, r in enumerate(reqs):
        if r is None:
            continue
        en |= 1 << c
        we |= r[0] << c
        dut.memreq_addr_i[c].value = r[1]
        dut.memreq_din_i[c].value = r[2]
        dut.memreq_sel_i[c].value = r[3]
    dut.memreq_en_i.value = en
    dut.memreq_we_i.value = we

def check(dut, model, mem, reqs, cycle):
    stall = int(dut.wb_stall.value)
    full = int(dut.full.value)
    busy = int(dut.memreq_busy_o.value)
    higher = 0
    accepted = None
    for c, r in enumerate(reqs):
        assert (busy >> c) & 1 == int(stall or full or higher), f"busy[{c}] wrong"
        if r is not None and not (busy >> c) & 1:
            accepted = c
        higher = higher or r is not None
    assert int(dut.wb_stb.value) == int(higher and not full), "wb_stb wrong"
    assert (accepted is not None) == bool(int(dut.wb_stb.value) and not stall), "bus/client disagree"
    if accepted is not None:
        we, addr, data, bits = reqs[accepted]
        assert int(dut.wb_we.value) == we, "wrong bus we"
        assert int(dut.wb_addr.value) == addr, "wrong bus addr"
        if we:
            assert int(dut.wb_wdata.value) == data, "wrong bus wdata"
            assert int(dut.wb_sel.value) == bits, "wrong bus sel bits"
        else:
            assert int(dut.wb_sel.value) == 0xFFFF
        mem.accept(cycle, we, addr, data, bits)
        model.accept(accepted, we, addr, data, bits)
        assert len(mem.queue) <= DEPTH - 1, "too many reqs"
    if mem.queue or int(dut.wb_stb.value):
        assert int(dut.wb_cyc.value) == 1, "wb_cyc dropped"
    ack = int(dut.memreq_ack_o.value)
    if int(dut.wb_ack.value):
        c, data = model.expected.popleft()
        assert ack == 1 << c, f"ack: {ack:b} vs expected {1 << c:b}"
        if data is not None:
            res = int(dut.memreq_dout_o.value)
            assert res == data, f"client: {c} -- {res:x} vs expected {data:x}"
        return accepted, 1
    assert ack == 0, "ack without wb_ack"
    return accepted, 0

def rreqs(rng, c, count):
    return [(rng.randrange(2), c * 64 + rng.randrange(64), rng.getrandbits(128), rng.getrandbits(16))
            for _ in range(count)]

async def reset(dut):
    dut.rst.value = 0
    dut.memreq_en_i.value = 0
    dut.memreq_we_i.value = 0
    for c in range(int(dut.N.value)):
        dut.memreq_addr_i[c].value = 0
        dut.memreq_din_i[c].value = 0
        dut.memreq_sel_i[c].value = 0
    dut.wb_stall.value = 0
    dut.wb_ack.value = 0
    dut.wb_rdata.value = 0
    await ClockCycles(dut.clk, 1)
    dut.rst.value = 1
    await ClockCycles(dut.clk, 5)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 5)

async def run(dut, rng, clients, rate, s_rate, delay):
    mem = Memory(rng, delay)
    model = Model()
    clients = [deque(c) for c in clients]
    reqs = [None] * len(clients)
    checked = 0
    most = 0
    cycle = 0
    while any(clients) or any(r is not None for r in reqs) or mem.queue:
        await FallingEdge(dut.clk)
        cycle += 1
        for c in range(len(clients)):
            if reqs[c] is None and clients[c] and rng.random() < rate:
                reqs[c] = clients[c].popleft()
        drive(dut, reqs)
        dut.wb_stall.value = int(rng.random() < s_rate)
        ack, rdata = mem.respond(cycle)
        dut.wb_ack.value = ack
        dut.wb_rdata.value = rdata
        await ReadOnly()
        accepted, acked = check(dut, model, mem, reqs, cycle)
        checked += acked
        most = max(most, len(mem.queue))
        if accepted is not None:
            reqs[accepted] = None
    await FallingEdge(dut.clk)
    drive(dut, reqs)
    dut.wb_ack.value = 0
    await ReadOnly()
    assert int(dut.empty.value) == 1, "fifo not empty"
    assert not model.expected, "no ack"
    return checked, most, model.order

@cocotb.test()
async def test_write_read(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)
    n = int(dut.N.value)
    reqs = [(1, 5, 0x1434, 0xFFFF), (1, 5, 0xDEADBEEF, 0x0003), (0, 5, 0, 0)]
    clients = [reqs] + [[] for _ in range(n - 1)]
    checked, most, order = await run(dut, random.Random(1434), clients, 1, 0, 1)
    assert checked == 3, f"acks: {checked} vs expected 3"

@cocotb.test()
async def test_priority(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)
    n = int(dut.N.value)
    rng = random.Random(1434)
    clients = [rreqs(rng, c, 3) for c in range(n)]
    checked, most, order = await run(dut, rng, clients, 1, 0, 5)
    assert order == sorted(order), f"order: {order} vs expected {sorted(order)}"

@cocotb.test()
async def test_full(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)
    n = int(dut.N.value)
    rng = random.Random(6205)
    clients = [rreqs(rng, c, 40) for c in range(n)]
    checked, most, order = await run(dut, rng, clients, 1, 0, 80)
    assert most == DEPTH - 1, f"in flight: {most} vs expected {DEPTH - 1}"

@cocotb.test()
async def test_random(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    await reset(dut)
    n = int(dut.N.value)
    for seed, rate, s_rate, delay in [(1434, 0.67, 0.335, 20), (143434, 0.335, 0.5, 5), (0x1434, 0.9, 0.1434, 40)]:
        rng = random.Random(seed)
        clients = [rreqs(rng, c, 300) for c in range(n)]
        checked, most, order = await run(dut, rng, clients, rate, s_rate, delay)
        assert checked == 300 * n, f"acks: {checked} vs expected {300 * n}"

def is_runner():
    hdl_toplevel_lang = os.getenv("HDL_TOPLEVEL_LANG", "verilog")
    sim = os.getenv("SIM", "icarus")
    proj_path = Path(__file__).resolve().parent.parent
    sys.path.append(str(proj_path / "sim" / "model"))
    sources = [proj_path / "hdl" / "dram_arbiter.sv"]
    sources += [proj_path / "hdl" / "command_fifo.sv"]
    build_test_args = ["-Wall"]
    hdl_toplevel = "dram_arbiter"
    sys.path.append(str(proj_path / "sim"))
    runner = get_runner(sim)
    for n in NS:
        build_dir = proj_path / "sim" / "sim_build"
        parameters = {"N": n, "DEPTH": DEPTH}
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
