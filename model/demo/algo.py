# main algorithm, moves pixels around
# (y, x) -> y*320+x

from model.demo.png import load_image
from random import randint

LAMBDA = 0

def run_algo(IT = 10000, son_path='model/data/son.png', src_path='model/data/source.png'):
    son_pixels = load_image(son_path)
    src_pixels = load_image(src_path)

    def cost(src_id, dest_id):
        src_y, src_x = src_id // 320, src_id % 320
        dest_y, dest_x = dest_id // 320, dest_id % 320
        src_pixel = src_pixels[src_y][src_x]
        dest_pixel = son_pixels[dest_y][dest_x]
        penalty = LAMBDA * ((src_x - dest_x) ** 2 + (src_y - dest_y) ** 2)
        return sum([(src_pixel[i] - dest_pixel[i]) ** 2 for i in range(3)])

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
