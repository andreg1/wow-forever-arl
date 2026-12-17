#!/usr/bin/env python3
"""Draws the GPH Tracker's button glyphs into ARLE_QoL/Media/GPHGlyphs.tga.

128 x 32, four 32 x 32 cells, left to right (GPHTracker/UI.lua picks them
with SetTexCoord); white on transparent, tinted in game with SetVertexColor
so they follow the theme's text and accent colours:
  0 play   a right-pointing triangle
  1 pause  two bars
  2 stop   a square
  3 reset  a circular arrow, turning clockwise

Our own drawing (plain maths, no outside art), 4 x 4 supersampled.
Run from the repo root:
  python3 tools/gph_tga.py
"""
import math
import os
import struct

CELL = 32
W, H = CELL * 4, CELL
SS = 4
C = CELL / 2.0


def play(x, y):
    # triangle: left edge at 10, tip at 25, height 18
    if x < 10 or x > 25:
        return False
    half = 9.5 * (25 - x) / 15.0
    return abs(y - C) <= half


def pause(x, y):
    return 8 <= y <= 24 and (9 <= x <= 14 or 18 <= x <= 23)


def stop(x, y):
    return 9 <= x <= 23 and 9 <= y <= 23


def reset(x, y):
    dx, dy = x - C, y - C
    r = math.hypot(dx, dy)
    # angle from the top, clockwise, in degrees
    a = (math.degrees(math.atan2(dx, -dy)) + 360) % 360
    if 6.2 <= r <= 9.8 and 35 <= a <= 320:
        return True
    # the arrowhead at the arc's top-left end (a = 320), pointing clockwise
    end = math.radians(320)
    ex, ey = C + 8.0 * math.sin(end), C - 8.0 * math.cos(end)
    tx, ty = math.cos(end), math.sin(end)  # tangent, clockwise
    nx, ny = math.sin(end), -math.cos(end)  # outward normal
    px, py = x - ex, y - ey
    along = px * tx + py * ty  # 0 at the base, 7 at the tip
    across = px * nx + py * ny
    return 0 <= along <= 7 and abs(across) <= 6.0 * (1 - along / 7.0)


CELLS = [play, pause, stop, reset]


def pixel(px, py):
    fn = CELLS[px // CELL]
    cx = px % CELL
    hit = 0
    for sy in range(SS):
        for sx in range(SS):
            if fn(cx + (sx + 0.5) / SS, py + (sy + 0.5) / SS):
                hit += 1
    a = round(255 * hit / (SS * SS))
    return (255, 255, 255, a)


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


if __name__ == "__main__":
    out = os.path.join("ARLE_QoL", "Media", "GPHGlyphs.tga")
    write_tga(out, W, H, pixel)
    print("wrote", out)
