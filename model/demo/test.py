# Bing-Dong Liu (bingdong)

'''
from model.demo.algo import run_basic
from model.demo.png import load_image, write_image

src_pixels = load_image('model/data/source.png')

for l in [0, 0.25, 0.5, 0.75, 1]:
    for x in range(1, 21):
        perm = run_basic(LAMBDA=l, IT=10000 * x)
        write_image(src_pixels, perm, f'model/out/dest_{l}_{10000 * x}.png')
        print(l, x)
'''
from model.demo.algo import run_basic, run_grouped
from model.demo.png import load_image, write_image

src_pixels = load_image('model/data/source2.png')

perm = run_grouped(LAMBDA=0.5, IT=10000, K=32, src_path='model/data/source2.png')
write_image(src_pixels, perm, 'result.png')

perm = run_basic(LAMBDA=0.5, IT=2000000, src_path='model/data/source2.png')
write_image(src_pixels, perm, 'result_basic.png')
