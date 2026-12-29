#!/usr/bin/env python3
"""The picture on the original's monitor, from a work/dos_tap.py recording.

A screen record holds the VGA's own state: display start, row offset, line
compare, pel panning, the DAC and four planes.  `scan` reads them the way the
VGA does, 200 lines of 320 pixels.

    python work/dos_screen.py cs000 --sheet 40 build/dos/cs000.png
"""
import argparse
import struct
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from dos_tap import OUT, records                                    # noqa: E402


def scan(data):
    """(200x320 palette numbers, 256x3 six-bit palette) of a screen record."""
    hi, lo, offset, r18, r07, r09, pan, _ = data[:8]
    pal = np.frombuffer(data, np.uint8, 768, 8).reshape(256, 3)
    n = (len(data) - 776) // 4
    vram = np.frombuffer(data, np.uint8, n * 4, 776).reshape(4, n).T.reshape(-1)     # pixel = 4*address+plane
    start, stride = hi << 8 | lo, offset * 2
    compare = r18 | (r07 >> 4 & 1) << 8 | (r09 >> 6 & 1) << 9
    out = np.zeros((200, 320), np.uint8)
    row, shift = start, (pan & 7) >> 1
    for y in range(200):
        at = row * 4 + shift
        out[y] = vram[at:at + 320]
        row += stride
        if y * 2 + 1 == compare or y * 2 == compare:                # each line is scanned twice
            row, shift = 0, shift if not PAN_COMPAT else 0
    return out, pal


PAN_COMPAT = True               # attribute mode bit 5: the part below the split does not pan


def main():
    a = argparse.ArgumentParser()
    a.add_argument("name")
    a.add_argument("--sheet", type=int, default=0, help="every n-th screen")
    a.add_argument("out", type=Path)
    a = a.parse_args()
    from PIL import Image
    pics = []
    k = 0
    for r in records(OUT / a.name / "C/TAP.LOG"):
        if len(r["data"]) > 776:
            if k % max(1, a.sheet) == 0:
                px, pal = scan(r["data"])
                pics.append((pal[px].astype(int) * 255 // 63).astype(np.uint8))
            k += 1
    print(k, "screens,", len(pics), "shown")
    cols = 5
    rows = -(-len(pics) // cols)
    sheet = np.zeros((rows * 104, cols * 164, 3), np.uint8)
    for i, p in enumerate(pics):
        y, x = divmod(i, cols)
        sheet[y * 104:y * 104 + 100, x * 164:x * 164 + 160] = p[::2, ::2]
    Image.fromarray(sheet).save(a.out)


if __name__ == "__main__":
    main()
