# Author: Patrick Chu (p96chu)
#
# Given an input mapping of seed IDs to final coordinates, and a mapping of seed IDs to RGB888,
# generate frames/animation of pixels moving to their destination.
#
# References:

import numpy as np
import imageio
import random

from model.demo.jfa import frame_JFA
from model.demo.algo import run_algo
from model.demo.png import load_image, write_image

from model.demo.timing import timed

IMAGE_WIDTH = 320
IMAGE_HEIGHT = 180
HRES = 1280
VRES = 720
TIMESTEPS = 128

@timed
def animate(dest: list, rgb: np.ndarray, path: str):
    current_loc = initial_loc()
    increments = get_increments(dest)

    seed_counts = []
    overflows = []
    with imageio.get_writer(path, fps=30, codec="libx264") as writer:
        frame_seed = initial_frame()
        for _ in range(30):
            writer.append_data(seed_to_rgb(frame_seed, rgb))
        writer.append_data(seed_to_rgb(frame_seed, rgb))

        for t in range(TIMESTEPS):
            current_loc = current_loc + increments
            frame_seed, seed_count_tiles, overflow_tiles = frame_JFA(frame_seed, current_loc)
            seed_counts.append(seed_count_tiles)
            overflows.append(overflow_tiles)
            # print(f"completed frame {t+1}.")
            writer.append_data(seed_to_rgb(frame_seed, rgb))

        for _ in range(30):
            writer.append_data(seed_to_rgb(frame_seed, rgb))

    seed_counts = np.array(seed_counts, dtype=np.int16)
    print(f"Seed Counts / Tile, Mean: {np.mean(seed_counts)}")
    print(f"Seed Counts / Tile, Max : {np.max (seed_counts)}")
    print(f"Seed Counts / Tile, Mean of Max across frames: {np.mean(np.max(seed_counts, axis=1))}")

    overflows = np.array(overflows, dtype=np.int16)
    print(f"Overflows / Tile, Mean: {np.mean(overflows)}")
    print(f"Overflows / Tile, Max : {np.max (overflows)}")
    print(f"Overflows / Tile, Mean of Max across frames: {np.mean(np.max(overflows, axis=1))}")


def seed_to_rgb(frame_seed: np.ndarray, seed_rgb: np.ndarray):
    return seed_rgb.reshape(-1, 3)[frame_seed]

def initial_frame():
    """
    Upscales by factor of 4
    """
    frame = np.ndarray((VRES, HRES), dtype=np.int32)
    for seed in range(IMAGE_HEIGHT * IMAGE_WIDTH):
        x = seed % IMAGE_WIDTH
        y = seed // IMAGE_WIDTH

        frame[y*4:y*4+4, x*4:x*4+4] = seed

    return frame

def initial_loc():
    seed_loc = []
    for seed in range(IMAGE_HEIGHT * IMAGE_WIDTH):
        x = (seed % IMAGE_WIDTH) * 4 + 1.5
        y = (seed // IMAGE_WIDTH) * 4 + 1.5

        seed_loc.append([y, x])

    return np.array(seed_loc)

def get_increments(dest: list):
    """
    Calculates delta coordinates per animation frame. Assumes 4x upscale.
    """
    increments = []
    for seed in range(IMAGE_HEIGHT * IMAGE_WIDTH):
        delta_y = ((dest[seed] // IMAGE_WIDTH) - (seed // IMAGE_WIDTH)) * 4 / TIMESTEPS
        delta_x = ((dest[seed] % IMAGE_WIDTH) - (seed % IMAGE_WIDTH)) * 4 / TIMESTEPS

        increments.append([delta_y, delta_x])

    return np.array(increments)

# def random_animation():
#     dest = list(range(IMAGE_HEIGHT * IMAGE_WIDTH))
#     random.shuffle(dest)
#     dest = np.array([(i // IMAGE_WIDTH, i % IMAGE_WIDTH) for i in dest])

#     seed_rgb = np.random.randint(0, 256, size=(IMAGE_HEIGHT * IMAGE_WIDTH + 1, 3), dtype=np.uint8)
#     seed_rgb[-1] = [0, 0, 0]

#     animate(dest, seed_rgb)

def test_animation():
    src_pixels = load_image('model/data/source.png')
    perm = run_algo(LAMBDA = 1, IT = 10000)
    write_image(src_pixels, perm, 'model/out/animation_test.png')

    animate(perm, np.array(src_pixels, dtype=np.uint8), 'model/out/animation_test.mp4')

if __name__ == '__main__':
    test_animation()
