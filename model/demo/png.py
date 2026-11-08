# Bing-Dong Liu (bingdong)

# loading/writing images

from PIL import Image

# returns (320*180, 3) array
def load_image(path):
    with Image.open(path) as image:
        image = image.convert("RGB")
        assert image.size == (320, 180)
        return [[list(image.getpixel((x, y))) for x in range(320)] for y in range(180)]

def write_image(pixels, perm, path):
    image = Image.new("RGB", (320, 180))
    for src_id, dest_id in enumerate(perm):
        rgb = pixels[src_id // 320][src_id % 320]
        image.putpixel((dest_id % 320, dest_id // 320), tuple(rgb))
    image.save(path)
