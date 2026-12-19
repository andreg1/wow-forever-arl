#!/usr/bin/env python3
"""Draws ARL's own panel signs into ARLExtensions/Media/ (64 x 64 TGA each).

Flat white on transparent, bold shapes, in the style of Forever Leveling
BiS's drawn signs (its Media/Panel*.tga and Sign*.tga, which ARL copies with
its author's permission for the ARL theme): tinted in game with
SetVertexColor (grey at rest, the accent when lit). These are the signs FLB
has no picture for:
  SignLayers  three stacked layers (Layer Bridge)
  SignCoin    a stack of coins (GPH Tracker)
  SignLayout  a window split in two panes (Dungeon Helper's size switch)

Our own drawing (plain maths, no outside art), 4 x 4 supersampled.
Run from the repo root:
  python3 tools/panel_icons.py
"""
import math
import os
import struct

SIZE = 64
SS = 4
OUT = os.path.join("ARLExtensions", "Media")


def diamond(x, y, cy, hw, hh, cx=32.0):
    return abs(x - cx) / hw + abs(y - cy) / hh <= 1.0


def layers(x, y):
    # a filled top layer, then two chevron bands under it, each a lower
    # diamond with the one above it cut away (and a gap)
    if diamond(x, y, 19, 26, 12):
        return True
    for cy in (31, 43):
        if diamond(x, y, cy, 26, 12) and not diamond(x, y, cy - 8, 30, 14) and y > cy - 4:
            return True
    return False


def ellipse(x, y, cx, cy, rx, ry):
    return ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0


def disc(x, y, top):
    # a coin seen from the side: its top face, its edge, its bottom curve
    return (ellipse(x, y, 32, top, 23, 7) or (9 <= x <= 55 and top <= y <= top + 7)
            or ellipse(x, y, 32, top + 7, 23, 7))


def coin(x, y):
    # a stack of three coins, a gap between each, a groove on the top face
    tops = (13, 25, 37)
    for i, top in enumerate(tops):
        if not disc(x, y, top):
            continue
        for upper in tops[:i]:
            if disc(x, y, upper) or disc(x, y - 3, upper):
                return i == 0
        if i == 0 and ellipse(x, y, 32, top, 15, 4) and not ellipse(x, y, 32, top, 11, 2.2):
            return False
        return True
    return False


def layout(x, y):
    # a window outline 6 px thick with a title bar and a split down the left third
    if not (6 <= x <= 58 and 9 <= y <= 55):
        return False
    edge = x < 12 or x > 52 or y < 15 or y > 49
    bar = 15 <= y <= 21
    split = 25 <= x <= 30 and y >= 15
    return edge or bar or split


def render(shape):
    pixels = bytearray()
    # TGA rows bottom to top (origin bottom left)
    for row in range(SIZE - 1, -1, -1):
        for col in range(SIZE):
            hit = 0
            for sy in range(SS):
                for sx in range(SS):
                    if shape(col + (sx + 0.5) / SS, row + (sy + 0.5) / SS):
                        hit += 1
            a = round(255 * hit / (SS * SS))
            pixels += bytes((255, 255, 255, a))  # BGRA
    return pixels


def write(name, shape):
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 8)
    path = os.path.join(OUT, name + ".tga")
    with open(path, "wb") as f:
        f.write(header)
        f.write(render(shape))
    print("wrote", path)


if __name__ == "__main__":
    write("SignLayers", layers)
    write("SignCoin", coin)
    write("SignLayout", layout)
