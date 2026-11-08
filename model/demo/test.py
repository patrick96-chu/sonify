from model.demo.algo import run_algo
from model.demo.png import load_image, write_image

src_pixels = load_image('data/source.png')

for x in range(1, 21):
    perm = run_algo(10000 * x)
    write_image(src_pixels, perm, f'out/dest_{10000 * x}.png')
