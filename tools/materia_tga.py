#!/usr/bin/env python3
"""Draws the FF VII theme's art into ARLExtensions/Media:

Materia.tga, 256 x 32, eight 32 x 32 cells, left to right (Skin.lua picks
them with SetTexCoord):
  0 orb    a grey shaded sphere, tinted in game with SetVertexColor
  1 shine  the orb's white highlight and rim light, drawn untinted on top
  2 slot   an empty materia slot: a dark hole in a silver ring
  3 glow   a soft round glow, tinted in game
  4 hand   the pointing glove cursor, 24 x 14 at the cell's top left
  5 sound  a speaker with sound waves (the menu sounds are on), 16 x 14
  6 muted  the speaker with a cross (off), 16 x 14
  7        empty

Dash.tga, 16 x 2: one dash of a text box's underline (13 on, 3 off), tiled.

Our own drawing (plain maths and a hand-placed pixel glove; no outside art).
Run from the repo root:
  python3 tools/materia_tga.py
"""
import math
import struct
import sys

CELL = 32
W, H = CELL * 8, CELL
SS = 4  # supersamples per axis
ORB_R = 10.6  # sits inside the slot's ring
RING_OUT, RING_IN = 15.0, 11.6


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def orb(x, y):
    r = math.hypot(x, y) / ORB_R
    if r > 1:
        return None
    nx, ny = x / ORB_R, y / ORB_R
    nz = math.sqrt(max(0.0, 1 - nx * nx - ny * ny))
    lx, ly, lz = -0.45, -0.55, 0.70
    ln = math.sqrt(lx * lx + ly * ly + lz * lz)
    diffuse = max(0.0, (nx * lx + ny * ly + nz * lz) / ln)
    core = math.exp(-(r / 0.5) ** 2)  # materia glow from inside
    lum = (0.28 + 0.72 * diffuse) * (0.6 + 0.4 * nz) + 0.22 * core
    v = clamp(lum)
    return (v, v, v, 1.0)


def shine(x, y):
    r = math.hypot(x, y) / ORB_R
    if r > 1:
        return None
    nx, ny = x / ORB_R, y / ORB_R
    d = math.hypot(nx + 0.36, ny + 0.40)
    a = 0.95 * math.exp(-(d / 0.20) ** 2)
    # a faint rim light, bottom right
    rim = clamp((r - 0.72) / 0.28) * clamp((nx + ny) / 1.2)
    a += 0.30 * rim
    return (1.0, 1.0, 1.0, clamp(a))


def slot(x, y):
    r = math.hypot(x, y)
    if r > RING_OUT:
        return None
    # light from the top left on the ring, inner shadow in the hole
    t = clamp((x + y) / (2 * RING_OUT) + 0.5)  # 0 top left .. 1 bottom right
    if r >= RING_OUT - 1.0:
        return (0.06, 0.06, 0.09, 1.0)  # outline
    if r >= RING_IN:
        light = (0.925, 0.933, 0.949)  # #eceef2
        dark = (0.33, 0.34, 0.42)
        return mix(light, dark, t) + (1.0,)
    if r >= RING_IN - 1.0:
        return (0.10, 0.10, 0.20, 1.0)  # ring's inner edge
    deep = (0.03, 0.03, 0.08)
    lit = (0.10, 0.11, 0.26)
    return mix(deep, lit, t) + (0.95,)


def glow(x, y):
    r = math.hypot(x, y) / 16.0
    if r > 1:
        return None
    return (1.0, 1.0, 1.0, (1 - r) ** 2)


# The glove, pointing right: cuff on the left, thumb on top, the index
# finger out, three fingers curled under it. K outline, W white, L light
# grey shading, G the cuff's shadow.
HAND = [
    "........KKKKK...........",
    ".......KWWWWLK..........",
    "......KWWWWWWLKKKKKKKKK.",
    "KKKK.KWWWWWWWWWWWWWWWWLK",
    "KWLKKWWWWWWWWWWWWWWWWWLK",
    "KWLKWWWWWWWLKKKKKKKKKKK.",
    "KWLKWWWWWWWWWWWWLK......",
    "KWLKWWWWWWWLKKKKK.......",
    "KWLKWWWWWWWWWWWWLK......",
    "KWLKWWWWWWWLKKKKK.......",
    "KWLKWWWWWWWWWWWLK.......",
    "KWLKLWWWWWWLKKKK........",
    "KGGKKLLLLLLK............",
    "KKKK.KKKKKK.............",
]
HAND_COLORS = {
    "K": (0.06, 0.06, 0.09, 1.0),
    "W": (0.97, 0.97, 0.98, 1.0),
    "L": (0.72, 0.73, 0.80, 1.0),
    "G": (0.45, 0.46, 0.56, 1.0),
    "R": (0.91, 0.22, 0.22, 1.0),  # the cross (materia-ui's #e83838)
}


# The speaker for the sound toggle (W white, L shading, K outline; the
# waves right of column 8 turn white below).
SPEAKER = [
    "......KK........",
    ".....KWK......K.",
    "....KWWK..K....K",
    "KKKKWWWK...K...K",
    "KWWWWWWK.K..K..K",
    "KWWWWWWK..K.K..K",
    "KWWWWWWK..K.K..K",
    "KWWWWWWK.K..K..K",
    "KLLLLWWK...K...K",
    "KKKKLWWK..K....K",
    "....KLWK......K.",
    ".....KLK........",
    "......KK........",
]
SPEAKER = [r[:9] + r[9:].replace("K", "W") for r in SPEAKER]  # white waves
MUTED = [r[:9] + "......." for r in SPEAKER]
for y, x in ((3, 10), (4, 11), (5, 12), (6, 13), (7, 14), (3, 14), (4, 13), (6, 11), (7, 10), (5, 12)):
    MUTED[y] = MUTED[y][:x] + "R" + MUTED[y][x + 1:]


def art_pixel(art, px, py):
    if py < len(art) and px < len(art[py]):
        c = HAND_COLORS.get(art[py][px])
        if c:
            return tuple(int(round(v * 255)) for v in c)
    return (0, 0, 0, 0)


def hand_pixel(px, py):
    return art_pixel(HAND, px, py)


def empty(x, y):
    return None


CELLS = [orb, shine, slot, glow, HAND, SPEAKER, MUTED, empty]


def pixel(cell, px, py):
    acc = [0.0, 0.0, 0.0, 0.0]
    for sy in range(SS):
        for sx in range(SS):
            x = px + (sx + 0.5) / SS - CELL / 2
            y = py + (sy + 0.5) / SS - CELL / 2
            c = cell(x, y)
            if c:
                r, g, b, a = c
                acc[0] += r * a
                acc[1] += g * a
                acc[2] += b * a
                acc[3] += a
    n = SS * SS
    a = acc[3] / n
    if a <= 0:
        return (0, 0, 0, 0)
    # straight (not premultiplied) colour
    return tuple(int(round(clamp(acc[i] / acc[3]) * 255)) for i in range(3)) + (int(round(a * 255)),)


def write_tga(path, w, h, fn):
    rows = []
    for py in range(h):  # top row first (descriptor bit 5)
        row = bytearray()
        for px in range(w):
            r, g, b, a = fn(px, py)
            row += bytes((b, g, r, a))
        rows.append(bytes(row))
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 0x28)
    with open(path, "wb") as f:
        f.write(header + b"".join(rows))


def materia(px, py):
    cell = CELLS[px // CELL]
    if isinstance(cell, list):
        return art_pixel(cell, px % CELL, py)
    return pixel(cell, px % CELL, py)


def dash(px, py):
    return (255, 255, 255, 255) if px < 13 else (0, 0, 0, 0)


def main(folder):
    assert all(len(r) <= CELL for r in HAND)
    write_tga(folder + "/Materia.tga", W, H, materia)
    write_tga(folder + "/Dash.tga", 16, 2, dash)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "ARLExtensions/Media")
