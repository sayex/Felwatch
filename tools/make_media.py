#!/usr/bin/env python3
"""Draws Felwatch's interface textures: white, anti-aliased shapes that the
addon tints with SetVertexColor. Run from the repository root:

    python3 tools/make_media.py

Writes uncompressed 32-bit TGA files with a top-left origin into
Felwatch/Media. Everything is computed here, with no image library, so the
output is the same on every machine.

The rounded rectangles are drawn for nine-slicing: the addon sets slice
margins equal to the corner radius, so one small file draws a panel of any
size with corners that keep their shape.
"""
import math
import os
import struct

OUT = os.path.join("Felwatch", "Media")
SAMPLES = 8  # per axis, per pixel


def rounded_box_distance(x, y, left, top, right, bottom, radius):
    """Signed distance from (x, y) to a rounded rectangle; negative inside."""
    cx = min(max(x, left + radius), right - radius)
    cy = min(max(y, top + radius), bottom - radius)
    inside_core = left + radius <= x <= right - radius or top + radius <= y <= bottom - radius
    if inside_core and left <= x <= right and top <= y <= bottom:
        return -min(x - left, right - x, y - top, bottom - y)
    return math.hypot(x - cx, y - cy) - radius


def coverage(width, height, inside):
    """Alpha per pixel: the share of sub-samples for which inside() holds."""
    rows = []
    for py in range(height):
        row = []
        for px in range(width):
            hits = 0
            for sy in range(SAMPLES):
                for sx in range(SAMPLES):
                    x = px + (sx + 0.5) / SAMPLES
                    y = py + (sy + 0.5) / SAMPLES
                    if inside(x, y):
                        hits += 1
            row.append(round(255 * hits / (SAMPLES * SAMPLES)))
        rows.append(row)
    return rows


def write_tga(name, rows):
    height, width = len(rows), len(rows[0])
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x28)
    pixels = bytearray()
    for row in rows:
        for alpha in row:
            pixels += bytes((255, 255, 255, alpha))  # B, G, R, A
    with open(os.path.join(OUT, name), "wb") as handle:
        handle.write(header + bytes(pixels))
    print("wrote", name, f"{width}x{height}")


def rounded(size, radius):
    return coverage(size, size, lambda x, y: rounded_box_distance(x, y, 0, 0, size, size, radius) <= 0)


def outline(size, radius, thickness=1.0):
    def inside(x, y):
        outer = rounded_box_distance(x, y, 0, 0, size, size, radius)
        inner = rounded_box_distance(x, y, thickness, thickness, size - thickness, size - thickness,
                                     max(radius - thickness, 0))
        return outer <= 0 < inner
    return coverage(size, size, inside)


def left_rounded(size, radius):
    # Rounded on the left only: the right half is a plain rectangle.
    def inside(x, y):
        if x >= size / 2:
            return True
        return rounded_box_distance(x, y, 0, 0, size + radius * 2, size, radius) <= 0
    return coverage(size, size, inside)


def circle(size):
    centre = size / 2
    return coverage(size, size, lambda x, y: math.hypot(x - centre, y - centre) <= centre)


def pill(width, height):
    radius = height / 2
    return coverage(width, height, lambda x, y: rounded_box_distance(x, y, 0, 0, width, height, radius) <= 0)


def shadow(size, inset, radius, spread):
    """A soft shadow: solid inside a rounded box, fading out over `spread`."""
    rows = []
    for py in range(size):
        row = []
        for px in range(size):
            d = rounded_box_distance(px + 0.5, py + 0.5, inset, inset, size - inset, size - inset, radius)
            alpha = 1.0 if d <= 0 else math.exp(-((d / (spread / 2.6)) ** 2))
            row.append(round(255 * alpha))
        rows.append(row)
    return rows


def main():
    os.makedirs(OUT, exist_ok=True)
    write_tga("Round2.tga", rounded(8, 2))       # slider tracks
    write_tga("Round4.tga", rounded(16, 4))      # buttons, inputs, badges
    write_tga("Round8.tga", rounded(32, 8))      # windows and cards
    write_tga("Line4.tga", outline(16, 4))       # outline for Round4
    write_tga("Line8.tga", outline(32, 8))       # outline for Round8
    write_tga("RoundLeft8.tga", left_rounded(32, 8))  # the sidebar
    write_tga("Circle.tga", circle(64))          # knobs, dots, swatches
    write_tga("Pill.tga", pill(64, 32))          # toggle tracks, drawn at 2:1
    write_tga("Shadow.tga", shadow(64, 24, 6, 24))  # window shadow, slice margins 30


if __name__ == "__main__":
    main()
