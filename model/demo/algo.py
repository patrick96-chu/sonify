# Bing-Dong Liu (bingdong)

# Algorithm for permutation optimization
# Indexed by (y, x) -> y*320+x

from model.demo.png import load_image
from random import seed, randint, sample
from scipy.optimize import linear_sum_assignment
from model.demo.timing import timed

# Random swaps
@timed
def run_basic(LAMBDA = 0, IT = 10000, son_path='model/data/son.png', src_path='model/data/source.png'):
    seed(1234)

    son_pixels = load_image(son_path)
    src_pixels = load_image(src_path)

    def cost(src_id, dest_id):
        src_y, src_x = src_id // 320, src_id % 320
        dest_y, dest_x = dest_id // 320, dest_id % 320
        src_pixel = src_pixels[src_y][src_x]
        dest_pixel = son_pixels[dest_y][dest_x]
        penalty = LAMBDA * ((src_x - dest_x) ** 2 + (src_y - dest_y) ** 2)
        return sum([(src_pixel[i] - dest_pixel[i]) ** 2 for i in range(3)]) + penalty

    perm = list(range(320 * 180))

    def step():
        id1 = randint(0, 320 * 180 - 1)
        id2 = randint(0, 320 * 180 - 1)
        while id1 == id2:
            id1 = randint(0, 320 * 180 - 1)
            id2 = randint(0, 320 * 180 - 1)

        cost_bef = cost(id1, perm[id1]) + cost(id2, perm[id2])
        cost_aft = cost(id1, perm[id2]) + cost(id2, perm[id1])
        if cost_aft < cost_bef:
            perm[id1], perm[id2] = perm[id2], perm[id1]

    for it in range(IT):
        step()
    return perm

# Batched hungarian matching (samples K )
@timed
def run_grouped(LAMBDA = 0, IT = 10000, K = 32, son_path='model/data/son.png', src_path='model/data/source.png'):
    seed(1234)

    son_pixels = load_image(son_path)
    src_pixels = load_image(src_path)

    def cost(src_id, dest_id):
        src_y, src_x = src_id // 320, src_id % 320
        dest_y, dest_x = dest_id // 320, dest_id % 320
        src_pixel = src_pixels[src_y][src_x]
        dest_pixel = son_pixels[dest_y][dest_x]
        penalty = LAMBDA * ((src_x - dest_x) ** 2 + (src_y - dest_y) ** 2)
        return sum([(src_pixel[i] - dest_pixel[i]) ** 2 for i in range(3)]) + penalty

    perm = list(range(320 * 180))

    def step():
        ids = sample(range(320 * 180), K)
        dests = [perm[i] for i in ids]

        costs = [[cost(i, d) for d in dests] for i in ids]
        rows, cols = linear_sum_assignment(costs)

        for r, c in zip(rows, cols):
            perm[ids[r]] = dests[c]

    for it in range(IT):
        step()
    return perm


def run_algo(LAMBDA = 0, IT = 10000, son_path='model/data/son.png', src_path='model/data/source.png'):
    # return run_basic(IT=IT, son_path=son_path, src_path=src_path)
    return run_grouped(LAMBDA=LAMBDA, IT=IT, son_path=son_path, src_path=src_path) # or this
