"""
Send an image to fpga via uart

Usage: python3 scripts/send_image.py [device] [image path]
sw[1]: 0 = src, 1 = tgt (load tgt first)
"""
from PIL import Image, ImageOps
import argparse
import sys
import zlib

WIDTH, HEIGHT = 320, 180
PIXELS_PER_PACKET = 256
ACK, NAK = 0x06, 0x15


def packet(num, data):
    header = num.to_bytes(2, "big") + len(data).to_bytes(2, "big")
    crc = zlib.crc32(header + data)
    return b"\x55\xAA" + header + data + crc.to_bytes(4, "big")


def packets(rgb):
    step = 3 * PIXELS_PER_PACKET
    return [packet(n, rgb[s:s + step]) for n, s in enumerate(range(0, len(rgb), step))]


def load(path):
    img = ImageOps.fit(Image.open(path).convert("RGB"), (WIDTH, HEIGHT))
    return img.tobytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("port")
    parser.add_argument("image")
    parser.add_argument("--baud", type=int, default=921600)
    args = parser.parse_args()

    import serial
    pkts = packets(load(args.image))
    with serial.Serial(args.port, args.baud, timeout=0.5) as s:
        for n, p in enumerate(pkts):
            for _ in range(11):
                s.reset_input_buffer()
                s.write(p)
                reply = s.read(1)
                if reply and reply[0] == ACK:
                    break
                res = "NAK" if reply and reply[0] == NAK else "timeout"
                print(f"packet {n}: {res}, resending", file=sys.stderr)
            else:
                print("fail")
                exit(0)
            print(f"\r{n + 1}/{len(pkts)} packets")
    print("done")


if __name__ == "__main__":
    main()
