# Bing-Dong Liu (bingdong)

from random import Random
from collections import deque

from cocotb.triggers import Timer

N = 320 * 180
DEST = 0x020000
TARGET = 0x180000


# same pixel sequence as the hardware sampler
def sample_ids():
    state = 0x9e3779b97f4a7c15
    while True:
        index = (state & 0x1ffff) - 1
        for _ in range(32):
            feedback = ((state >> 63) ^ (state >> 62) ^ (state >> 60) ^ (state >> 59)) & 1
            state = ((state << 1) & ((1 << 64) - 1)) | feedback
        if 0 <= index < N:
            yield index


def linear_sum_assignment(costs):
    K = len(costs)
    u = [0] * (K + 1)
    v = [0] * (K + 1)
    owner = [0] * (K + 1)
    previous = [0] * (K + 1)

    for row in range(1, K + 1):
        owner[0] = row
        col = 0
        best = [10**12] * (K + 1)
        used = [False] * (K + 1)

        while True:
            used[col] = True
            current_row = owner[col]
            delta = 10**12
            next_col = 0

            for j in range(1, K + 1):
                if used[j]:
                    continue
                reduced = costs[current_row - 1][j - 1] - u[current_row] - v[j]
                if reduced < best[j]:
                    best[j] = reduced
                    previous[j] = col
                if best[j] < delta:
                    delta = best[j]
                    next_col = j

            for j in range(K + 1):
                if used[j]:
                    u[owner[j]] += delta
                    v[j] -= delta
                else:
                    best[j] -= delta

            col = next_col
            if owner[col] == 0:
                break

        while col != 0:
            prev = previous[col]
            owner[col] = owner[prev]
            col = prev

    cols = [0] * K
    for col in range(1, K + 1):
        cols[owner[col] - 1] = col - 1
    return list(range(K)), cols


def run_algo(src_pixels, son_pixels, IT = 1000, hungarian = False):
    def cost(src_id, dest_id):
        src_y, src_x = src_id // 320, src_id % 320
        dest_y, dest_x = dest_id // 320, dest_id % 320
        src_pixel = [(src_pixels[src_id] >> shift) & 255 for shift in (16, 8, 0)]
        dest_pixel = [(son_pixels[dest_id] >> shift) & 255 for shift in (16, 8, 0)]
        penalty = (src_x - dest_x) ** 2 + (src_y - dest_y) ** 2
        return sum([(src_pixel[i] - dest_pixel[i]) ** 2 for i in range(3)]) + penalty

    perm = list(range(N))
    stream = sample_ids()
    swaps = 0

    def step():
        nonlocal swaps
        if hungarian:
            ids = []
            while len(ids) < 32:
                pixel_id = next(stream)
                if pixel_id not in ids:
                    ids.append(pixel_id)
            dests = [perm[i] for i in ids]

            costs = [[cost(i, d) for d in dests] for i in ids]
            rows, cols = linear_sum_assignment(costs)
            for r, c in zip(rows, cols):
                perm[ids[r]] = dests[c]
        else:
            id1 = next(stream)
            id2 = next(stream)
            while id1 == id2:
                id2 = next(stream)

            cost_bef = cost(id1, perm[id1]) + cost(id2, perm[id2])
            cost_aft = cost(id1, perm[id2]) + cost(id2, perm[id1])
            if cost_aft < cost_bef:
                perm[id1], perm[id2] = perm[id2], perm[id1]
                swaps += 1

    for it in range(IT):
        step()
    return perm, swaps


class Memory:
    def __init__(self, dut):
        self.dut = dut
        self.client = getattr(dut, 'sonify_inst', dut)
        self.arbiter = hasattr(dut, 'competitor_en_i')
        self.random = Random(6205) # fixed seed
        self.src_pixels = [self.random.getrandbits(24) for _ in range(N)]
        self.son_pixels = [self.random.getrandbits(24) for _ in range(N)]
        self.perm = [0xdeadbeefcafef00d1122334455667788] * (N // 8)
        self.pending = deque()
        self.cycle = 0
        self.slow = True
        self.immediate = False
        self.held = None
        self.writes = 0
        self.accepts = 0
        self.acks = 0
        self.other_acks = 0
        self.other_active = False
        self.allow_competitor = True
        self.dut.clk_i.value = 0
        self.dut.memreq_busy_i.value = 0
        self.dut.memreq_ack_i.value = 0
        self.dut.memreq_dout_i.value = 0
        if self.arbiter:
            self.dut.competitor_en_i.value = 0

    def read(self, address):
        if DEST <= address < DEST + N // 8:
            return self.perm[address - DEST]
        if 0 <= address < N // 2:
            a, b = self.src_pixels[2 * address:2 * address + 2]
            word = (0xa5 << 120) | (b << 96) | (0x12345678 << 64)
            word |= (0x5a << 56) | (a << 32) | 0x87654321
            return word
        assert TARGET <= address < TARGET + N // 5, f'unmapped read {address:x}'
        first = (address - TARGET) * 5
        word = 0xa5 << 120
        for lane in range(5):
            word |= self.son_pixels[first + lane] << (24 * lane)
        return word

    def complete(self, request):
        _, write, address, data, select, _ = request
        if not write:
            assert select == 0xffff
            return self.read(address)
        assert DEST <= address < DEST + N // 8, f'write outside permutation {address:x}'
        assert select in [3 << (2 * lane) for lane in range(8)], f'invalid byte mask {select:x}'
        mask = 0
        for byte in range(16):
            if (select >> byte) & 1:
                mask |= 255 << (8 * byte)
        word = address - DEST
        self.perm[word] = (self.perm[word] & ~mask) | (data & mask)
        self.writes += 1
        return 0

    def permutation(self):
        return [(self.perm[i // 8] >> (16 * (i % 8))) & 0xffff for i in range(N)]

    async def tick(self):
        dut = self.dut
        dut.clk_i.value = 0
        await Timer(1, unit='ns')
        reset = bool(dut.rst_i.value)
        busy = not reset and self.slow and self.cycle % 11 in (0, 1, 2)
        dut.memreq_busy_i.value = int(busy)
        dut.memreq_ack_i.value = 0
        dut.memreq_dout_i.value = 0
        if reset:
            self.pending.clear()
            self.held = None
            self.other_active = False
        if self.arbiter:
            if not reset and self.allow_competitor and self.cycle % 29 == 0:
                self.other_active = True
            dut.competitor_en_i.value = int(self.other_active)
        await Timer(2, unit='ns')
        take = not reset and bool(dut.memreq_en_o.value) and not busy
        request = None
        if take:
            request = (self.cycle, int(dut.memreq_we_o.value), int(dut.memreq_addr_o.value),
                       int(dut.memreq_din_o.value), int(dut.memreq_sel_o.value), self.other_active)
            self.accepts += 1
        complete = None
        if not reset and self.pending and self.pending[0][0] <= self.cycle:
            complete = self.pending.popleft()
        elif take and self.immediate:
            assert not self.arbiter
            complete = request
            request = None
        if request is not None:
            due = self.cycle + (1 + self.cycle % 7 if self.slow else 1)
            if self.pending:
                due = max(due, self.pending[-1][0] + 1)
            self.pending.append((due, *request[1:]))
        if complete is not None:
            dut.memreq_ack_i.value = 1
            dut.memreq_dout_i.value = self.complete(complete)
            self.acks += 1
        await Timer(2, unit='ns')
        client_en = bool(self.client.memreq_en_o.value)
        if reset:
            assert not client_en
        elif client_en:
            fields = tuple(int(getattr(self.client, name).value) for name in
                           ('memreq_we_o', 'memreq_addr_o', 'memreq_din_o', 'memreq_sel_o'))
            if self.held is not None:
                assert fields == self.held, 'request changed while stalled'
            self.held = fields if self.client.memreq_busy_i.value else None
        else:
            assert self.held is None, 'request withdrawn while stalled'
        if self.arbiter:
            expected_other_ack = complete is not None and complete[5]
            assert bool(dut.competitor_ack_o.value) == expected_other_ack
            self.other_acks += int(expected_other_ack)
            if self.other_active and not dut.competitor_busy_o.value:
                self.other_active = False
        dut.clk_i.value = 1
        await Timer(1, unit='ns')
        self.cycle += 1

    async def reset(self):
        self.dut.rst_i.value = 1
        for _ in range(3):
            await self.tick()
        self.dut.rst_i.value = 0
        await self.tick()
