# Bing-Dong Liu (bingdong)

import os

import cocotb

from sonify_test_utils import Memory, N, TARGET, run_algo


@cocotb.test()
async def test_sonify(dut):
    memory = Memory(dut)
    hungarian = bool(int(dut.USE_HUNGARIAN.value))
    IT = int(os.getenv('SONIFY_TEST_ITERATIONS', '8' if hungarian else '1000'))
    assert IT > 0
    dut.valid_i.value = 0
    dut.ready_i.value = 0
    dut.iterations_i.value = 0
    dut.target_addr_i.value = TARGET
    await memory.reset()

    async def start(limit):
        assert dut.ready_o.value
        dut.iterations_i.value = limit
        dut.target_addr_i.value = TARGET
        dut.valid_i.value = 1
        await memory.tick()
        dut.valid_i.value = 0
        dut.iterations_i.value = 0xffffffff
        dut.target_addr_i.value = TARGET + 0x10000

    async def finish(limit):
        for _ in range(2000000 + limit * 100000):
            if dut.valid_o.value:
                break
            await memory.tick()
        else:
            assert False, 'job timed out'
        expected, swaps = run_algo(memory.src_pixels, memory.son_pixels, IT=limit, hungarian=hungarian)
        assert memory.permutation() == expected
        assert int(dut.iterations_done_o.value) == limit
        assert int(dut.swaps_o.value) == swaps
        for _ in range(7):
            assert dut.valid_o.value and not dut.ready_o.value
            assert not memory.client.memreq_en_o.value
            await memory.tick()
            assert int(dut.iterations_done_o.value) == limit
        dut.ready_i.value = 1
        await memory.tick()
        dut.ready_i.value = 0
        assert dut.ready_o.value and not dut.valid_o.value
        print(f'passed {limit} iterations with exact permutation')

    memory.immediate = not memory.arbiter
    await start(0)
    await finish(0)
    memory.immediate = False
    await start(IT)
    await finish(IT)
    memory.slow = False
    memory.immediate = not memory.arbiter
    await start(1)
    await finish(1)

    memory.immediate = False
    memory.slow = True
    memory.allow_competitor = False
    before = memory.writes
    await start(IT if hungarian else max(IT, 32))
    for _ in range(2000000 + IT * 100000):
        if memory.writes > before + N:
            break
        await memory.tick()
    else:
        assert False, 'no algorithm write before reset'
    dut.valid_i.value = 0
    await memory.reset()
    await start(0)
    await finish(0)
    if memory.arbiter:
        assert memory.other_acks > 0
    print(f'passed reset recovery and {memory.other_acks} competing acknowledgments')
