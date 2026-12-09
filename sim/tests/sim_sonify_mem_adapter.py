# Bing-Dong Liu (bingdong)

import cocotb

from sonify_test_utils import Memory, N, TARGET


@cocotb.test()
async def test_mem_adapter(dut):
    memory = Memory(dut)
    dut.req_valid_i.value = 0
    dut.rsp_ready_i.value = 0
    dut.write_i.value = 0
    dut.kind_i.value = 0
    dut.index_i.value = 0
    dut.wdata_i.value = 0
    dut.target_addr_i.value = TARGET
    await memory.reset()

    async def transaction(kind, index, write = False, data = 0, immediate = False):
        memory.immediate = immediate
        dut.kind_i.value = kind
        dut.index_i.value = index
        dut.write_i.value = int(write)
        dut.wdata_i.value = data
        dut.req_valid_i.value = 1
        before = memory.accepts
        while memory.accepts == before:
            await memory.tick()
        dut.req_valid_i.value = 0
        dut.kind_i.value = 2
        dut.index_i.value = 57599
        dut.write_i.value = 0
        while not dut.rsp_valid_o.value:
            await memory.tick()
        if write:
            expected = 0
        elif kind == 0:
            expected = memory.permutation()[index]
        elif kind == 1:
            expected = memory.src_pixels[index]
        else:
            expected = memory.son_pixels[index]
        for _ in range(5):
            assert dut.rsp_valid_o.value
            assert int(dut.rdata_o.value) == expected
            assert not dut.req_ready_o.value and not dut.memreq_en_o.value
            await memory.tick()
        dut.rsp_ready_i.value = 1
        await memory.tick()
        dut.rsp_ready_i.value = 0
        assert not dut.rsp_valid_o.value

    for immediate in (False, True):
        for kind in range(3):
            for index in list(range(16)) + [319, 320, N - 2, N - 1]:
                await transaction(kind, index, immediate=immediate)
        for lane in range(8):
            before = list(memory.perm)
            data = 0x1234 + lane
            await transaction(0, lane, write=True, data=data, immediate=immediate)
            mask = 0xffff << (16 * lane)
            before[0] = (before[0] & ~mask) | (data << (16 * lane))
            assert memory.perm == before

    memory.immediate = False
    dut.req_valid_i.value = 1
    dut.kind_i.value = 1
    dut.index_i.value = 42
    while not memory.pending:
        await memory.tick()
    dut.req_valid_i.value = 0
    await memory.reset()
    assert not dut.rsp_valid_o.value
    await transaction(2, 42, immediate=True)
    assert memory.accepts > 100
