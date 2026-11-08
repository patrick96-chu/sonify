# Author: Patrick Chu (p96chu)
#
# Highest-level software model using random memory access.
# `tile_step` can be used on the whole frame to verify tiling works
#
# References: wikipedia jump flooding algorithm

import numpy as np
import math
from numba import njit

HRES = 1280
VRES = 720
TILE_SIZE = 50 # not including margins
MARGIN_SIZE = 7
PASS_STEPS = (4, 2, 1)

@njit(cache=True)
def tile_step(tile_in: np.ndarray, tile_origin: tuple, seed_loc: dict, step_size: int):
    seeds_seen = set()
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
                    seeds_seen.add(cand_seed)

                    dy = r + tile_origin[0] - seed_loc[cand_seed, 0]
                    dx = c + tile_origin[1] - seed_loc[cand_seed, 1]
                    cand_dist = dy * dy + dx * dx

                    if cand_dist < best_dist:
                        best_dist = cand_dist
                        best_seed = cand_seed

            tile_out[(r - step_size, c - step_size)] = best_seed

    return (tile_out, len(seeds_seen))

def frame_JFA(frame_in: np.ndarray, seed_loc: dict):
    """
    Divides frame into tiles, runs all JFA passes on each tile, reconstructs frame
    """
    frame_out = np.zeros((VRES, HRES), dtype=np.int32)
    seed_count_tiles = []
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
            for step_size in PASS_STEPS:
                temp_tile, seed_count_step = tile_step(temp_tile, origin, seed_loc, step_size)
                seed_count_tile = max(seed_count_tile, seed_count_step)
                origin = (origin[0] + step_size, origin[1] + step_size)

            write_y_h = min(VRES, tile_y + TILE_SIZE)
            write_x_h = min(HRES, tile_x + TILE_SIZE)

            frame_out[tile_y:write_y_h, tile_x:write_x_h] = temp_tile[:write_y_h - tile_y, :write_x_h - tile_x]
            seed_count_tiles.append(seed_count_tile)

    return frame_out, seed_count_tiles

# def get_jump_neighbors(center: tuple, step_size: int):
#     # assume all are in bounds
#     for dr in (-step_size, 0, step_size):
#         for dc in (-step_size, 0, step_size):
#             yield (center[0] + dr, center[1] + dc)

# def dist_func(a: tuple, b: tuple):
#     return (a[0] - b[0])**2 + (a[1] - b[1])**2
