# Author: Patrick Chu (p96chu)
#
# Highest-level software model using random memory access.
# `tile_step` can be used on the whole frame to verify tiling works
#
# References: wikipedia jump flooding algorithm

import numpy as np
import math
from collections.abc import MutableMapping
from numba import njit

HRES = 1280
VRES = 720
TILE_SIZE = 50 # not including margins
MARGIN_SIZE = 7
PASS_STEPS = (4, 2, 1)

# hardware-like seed table
LOG_SETS = 9
SETS = 2**LOG_SETS
WAYS = 4
CAM_SIZE = 16

@njit(cache=True)
def tile_step(tile_in: np.ndarray, tile_origin: tuple, seed_loc: np.ndarray, step_size: int):
    seeds_seen = [set(np.empty(0, dtype=np.int32)) for _ in range(SETS)]
    overflow_cam = set(np.empty(0, dtype=np.int32))
    height, width = tile_in.shape
    tile_out = np.full((height - 2 * step_size, width - 2 * step_size), -1, dtype=np.int32)

    for r in range(step_size, height - step_size):
        for c in range(step_size, width - step_size):
            if tile_in[(r, c)] == -1:
                continue

            # searching over 9 neighbors for best seed
            best_dist = math.inf
            best_seed = -1

            for dr in (-step_size, 0, step_size):
                for dc in (-step_size, 0, step_size):
                    cand_seed = tile_in[r + dr, c + dc]
                    if cand_seed == -1:
                        continue

                    mask = (SETS - 1)
                    lower_bits = cand_seed & mask
                    upper_bits = (cand_seed >> LOG_SETS) & mask
                    seed_hash = lower_bits ^ upper_bits

                    line = seeds_seen[seed_hash]
                    if cand_seed in line or cand_seed in overflow_cam:
                        pass
                    elif len(line) < WAYS:
                        line.add(cand_seed)
                    # elif len(overflow_cam) < CAM_SIZE:
                    else:
                        overflow_cam.add(cand_seed)

                    dy = r + tile_origin[0] - seed_loc[cand_seed, 0]
                    dx = c + tile_origin[1] - seed_loc[cand_seed, 1]
                    cand_dist = dy * dy + dx * dx

                    if cand_dist < best_dist:
                        best_dist = cand_dist
                        best_seed = cand_seed

            tile_out[(r - step_size, c - step_size)] = best_seed

    return (tile_out, sum([len(bucket) for bucket in seeds_seen]) + len(overflow_cam), len(overflow_cam))

def frame_JFA(frame_in: np.ndarray, seed_loc: dict):
    """
    Divides frame into tiles, runs all JFA passes on each tile, reconstructs frame
    """
    frame_out = np.zeros((VRES, HRES), dtype=np.int32)
    seed_count_tiles = []
    overflow_tiles = []
    for tile_y in range(0, VRES, TILE_SIZE):
        for tile_x in range(0, HRES, TILE_SIZE):
            tile = np.full((TILE_SIZE + 2*MARGIN_SIZE, TILE_SIZE + 2*MARGIN_SIZE), -1, dtype=np.int32)

            frame_x_l = max(0, tile_x - MARGIN_SIZE)
            frame_x_h = min(HRES, tile_x + TILE_SIZE + MARGIN_SIZE)
            frame_y_l = max(0, tile_y - MARGIN_SIZE)
            frame_y_h = min(VRES, tile_y + TILE_SIZE + MARGIN_SIZE)

            tile_x_l = frame_x_l - (tile_x - MARGIN_SIZE)
            tile_x_h = tile_x_l + frame_x_h - frame_x_l
            tile_y_l = frame_y_l - (tile_y - MARGIN_SIZE)
            tile_y_h = tile_y_l + frame_y_h - frame_y_l

            tile[tile_y_l:tile_y_h, tile_x_l:tile_x_h] = frame_in[frame_y_l:frame_y_h, frame_x_l:frame_x_h]

            origin = (tile_y - MARGIN_SIZE, tile_x - MARGIN_SIZE)
            temp_tile = tile
            seed_count_tile = 0
            overflow_tile = 0
            for step_size in PASS_STEPS:
                temp_tile, seed_count_step, overflow_step = tile_step(temp_tile, origin, seed_loc, step_size)
                seed_count_tile = max(seed_count_tile, seed_count_step)
                overflow_tile = max(overflow_tile, overflow_step)
                origin = (origin[0] + step_size, origin[1] + step_size)

            write_y_h = min(VRES, tile_y + TILE_SIZE)
            write_x_h = min(HRES, tile_x + TILE_SIZE)

            frame_out[tile_y:write_y_h, tile_x:write_x_h] = temp_tile[:write_y_h - tile_y, :write_x_h - tile_x]
            seed_count_tiles.append(seed_count_tile)
            overflow_tiles.append(overflow_tile)

    return frame_out, seed_count_tiles, overflow_tiles


# hardware-like hash set counter for seeds
# class SeedHashMapCounter():
#     """
#     Size-limited hash table + CAM COUNTER reflecting actual hardware limitations.
#     Only supports lookup, adding.
#     """
#     def __init__(self):
#         self.hash_table = [set() for _ in range(SETS)]
#         self.cam = set()

#     @staticmethod
#     def seed_hash(seed: int):
#         mask = (SETS - 1)
#         lower_bits = seed & mask
#         upper_bits = (seed >> LOG_SETS) & mask
#         return lower_bits ^ upper_bits

#     def __contains__(self, item: int):
#         return item in self.hash_table[self.seed_hash(item)] or item in self.cam

#     def add(self, key: int):
#         key_hash = self.seed_hash(key)
#         line = self.hash_table[key_hash]

#         if key in line:
#             return

#         if key in self.cam:
#             return

#         if len(line) < WAYS:
#             line.add(key)
#             return

#         if len(self.cam) < CAM_SIZE:
#             self.cam.add(key)
#             return

#         raise MemoryError(f"Memory out of slots for hash 0x{key_hash:X}")

#     def __len__(self):
#         count = 0
#         for line in self.hash_table:
#             count += len(line)
#         count += len(self.cam)
#         return count

#     def get_overflow_count(self):
#         return len(self.cam)
