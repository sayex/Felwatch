#!/usr/bin/env python3
"""Draws Felwatch's interface textures. Run from the repository root:

    python3 tools/make_media.py

Writes uncompressed 32-bit TGA files with a top-left origin into
Felwatch/Media. Everything is computed here, with no image library and no
random numbers, so the output is the same on every machine.

Two kinds of texture come out of it:

  White shapes (Round2, Round4, Circle, Check, Gem, Speaker, Bevel, EdgeFine,
  Grain, and the trackers' IconEdge and RingThin) that the addon tints with
  SetVertexColor, so one file serves every theme and every status.

  Painted pieces (Parchment, EdgeGold, Ring, Socket, Corner) whose colours
  are part of the drawing: the paper of the page, the gilded window frame,
  the ring round an icon, the well a control sits in, the corner ornament.

Boxes and frames are drawn for nine-slicing: the addon sets slice margins
(see SLICES in UI/Theme.lua), so one small file draws a panel of any size
with corners and edges that keep their shape.
"""
import math
import os
import struct

OUT = os.path.join("Felwatch", "Media")
SAMPLES = 8  # per axis, per pixel, for the white shapes
CLEAR = (0.0, 0.0, 0.0, 0.0)

# Where the light comes from in every painted piece: above and to the left.
LIGHT = (-0.55, -0.83)

# The metal of the frames, from its lit side to its shaded side.
GOLD_PALE = (1.00, 0.95, 0.74)
GOLD_LIGHT = (0.98, 0.84, 0.48)
GOLD_DARK = (0.44, 0.29, 0.10)
OUTLINE = (0.06, 0.04, 0.02)


# ---------------------------------------------------------------------------
# Small maths
# ---------------------------------------------------------------------------
def clamp(value, low=0.0, high=1.0):
    return low if value < low else high if value > high else value


def mix(a, b, t):
    return a + (b - a) * t


def mix3(a, b, t):
    return (mix(a[0], b[0], t), mix(a[1], b[1], t), mix(a[2], b[2], t))


def smoothstep(edge0, edge1, x):
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3 - 2 * t)


def over(base, top):
    """Straight-alpha `top` drawn over `base`."""
    ta, ba = top[3], base[3]
    alpha = ta + ba * (1 - ta)
    if alpha <= 0:
        return CLEAR
    keep = ba * (1 - ta)
    return ((top[0] * ta + base[0] * keep) / alpha, (top[1] * ta + base[1] * keep) / alpha,
            (top[2] * ta + base[2] * keep) / alpha, alpha)


def lattice(ix, iy, seed):
    """A fixed pseudo-random number in 0..1 for a grid point."""
    n = (ix * 374761393 + iy * 668265263 + seed * 362437) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    n ^= n >> 16
    return (n & 0xFFFFFF) / 0xFFFFFF


def value_noise(x, y, seed):
    ix, iy = math.floor(x), math.floor(y)
    fx, fy = x - ix, y - iy
    fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    top = mix(lattice(ix, iy, seed), lattice(ix + 1, iy, seed), fx)
    bottom = mix(lattice(ix, iy + 1, seed), lattice(ix + 1, iy + 1, seed), fx)
    return mix(top, bottom, fy)


def clouds(x, y, seed, octaves=4):
    """Layered value noise, 0..1."""
    total, weight, norm = 0.0, 0.5, 0.0
    for octave in range(octaves):
        total += weight * value_noise(x, y, seed + octave * 17)
        norm += weight
        x, y, weight = x * 2, y * 2, weight * 0.5
    return total / norm


def rounded_box_distance(x, y, left, top, right, bottom, radius):
    """Signed distance from (x, y) to a rounded rectangle; negative inside."""
    cx = min(max(x, left + radius), right - radius)
    cy = min(max(y, top + radius), bottom - radius)
    inside_core = left + radius <= x <= right - radius or top + radius <= y <= bottom - radius
    if inside_core and left <= x <= right and top <= y <= bottom:
        return -min(x - left, right - x, y - top, bottom - y)
    return math.hypot(x - cx, y - cy) - radius


def box_normal(x, y, size, radius):
    """Unit vector pointing out of a size x size rounded box at (x, y)."""
    step = 0.5
    gx = (rounded_box_distance(x + step, y, 0, 0, size, size, radius)
          - rounded_box_distance(x - step, y, 0, 0, size, size, radius))
    gy = (rounded_box_distance(x, y + step, 0, 0, size, size, radius)
          - rounded_box_distance(x, y - step, 0, 0, size, size, radius))
    length = math.hypot(gx, gy) or 1.0
    return gx / length, gy / length


def segment_distance(x, y, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    t = clamp(((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy))
    return math.hypot(x - (ax + dx * t), y - (ay + dy * t))


def ridge(across, facing):
    """Colour of a rounded metal ridge. `across` runs 0..1 from its outer
    side to its inner side; `facing` is how squarely its outer side faces
    the light, -1..1."""
    lit = facing * math.cos(math.pi * across)
    colour = mix3(GOLD_DARK, GOLD_LIGHT, clamp(0.5 + 0.5 * lit))
    crest = math.exp(-((across - 0.45) / 0.2) ** 2)
    return mix3(colour, GOLD_PALE, 0.3 * crest * clamp(0.6 + 0.4 * facing))


# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
def write_tga(name, rows):
    """rows of (r, g, b, a) in 0..1."""
    height, width = len(rows), len(rows[0])
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 0x28)
    pixels = bytearray()
    for row in rows:
        for r, g, b, a in row:
            pixels += bytes((round(255 * clamp(b)), round(255 * clamp(g)), round(255 * clamp(r)),
                             round(255 * clamp(a))))
    with open(os.path.join(OUT, name), "wb") as handle:
        handle.write(header + bytes(pixels))
    print("wrote", name, f"{width}x{height}")


def coverage(width, height, inside):
    """A white shape: alpha per pixel is the share of sub-samples inside."""
    rows = []
    for py in range(height):
        row = []
        for px in range(width):
            hits = 0
            for sy in range(SAMPLES):
                for sx in range(SAMPLES):
                    if inside(px + (sx + 0.5) / SAMPLES, py + (sy + 0.5) / SAMPLES):
                        hits += 1
            row.append((1.0, 1.0, 1.0, hits / (SAMPLES * SAMPLES)))
        rows.append(row)
    return rows


def paint(width, height, shader, samples=4):
    """A painted piece: shader(x, y) gives (r, g, b, a); each pixel is the
    alpha-weighted average of its sub-samples."""
    rows = []
    for py in range(height):
        row = []
        for px in range(width):
            r = g = b = a = 0.0
            for sy in range(samples):
                for sx in range(samples):
                    sr, sg, sb, sa = shader(px + (sx + 0.5) / samples, py + (sy + 0.5) / samples)
                    r, g, b, a = r + sr * sa, g + sg * sa, b + sb * sa, a + sa
            count = samples * samples
            row.append((r / a, g / a, b / a, a / count) if a > 0 else CLEAR)
        rows.append(row)
    return rows


# ---------------------------------------------------------------------------
# White shapes
# ---------------------------------------------------------------------------
def rounded(size, radius):
    return coverage(size, size, lambda x, y: rounded_box_distance(x, y, 0, 0, size, size, radius) <= 0)


def circle(size):
    centre = size / 2
    return coverage(size, size, lambda x, y: math.hypot(x - centre, y - centre) <= centre)


def shadow(size, inset, radius, spread):
    """A soft shadow: solid inside a rounded box, fading out over `spread`."""
    rows = []
    for py in range(size):
        row = []
        for px in range(size):
            d = rounded_box_distance(px + 0.5, py + 0.5, inset, inset, size - inset, size - inset, radius)
            row.append((1.0, 1.0, 1.0, 1.0 if d <= 0 else math.exp(-((d / (spread / 2.6)) ** 2))))
        rows.append(row)
    return rows


def check(size):
    """A tick: two strokes with round ends."""
    unit = size / 32
    points = [(6.5 * unit, 16.5 * unit), (13.0 * unit, 23.0 * unit), (25.5 * unit, 8.5 * unit)]

    def inside(x, y):
        return min(segment_distance(x, y, *points[0], *points[1]),
                   segment_distance(x, y, *points[1], *points[2])) <= 1.9 * unit
    return coverage(size, size, inside)


def speaker(size):
    """A loudspeaker with two sound waves, for the button that plays a
    sound: a small box, the cone opening out of it, two arcs beyond."""
    unit = size / 32

    def inside(x, y):
        x, y = x / unit, y / unit
        dy = abs(y - 16)
        if 4 <= x <= 9 and dy <= 3.6:
            return True
        if 9 <= x <= 15 and dy <= 3.6 + (x - 9) * 1.05:
            return True
        across = math.hypot(x - 15.5, y - 16)
        if x > 15.5 and math.degrees(math.atan2(dy, x - 15.5)) <= 48:
            return abs(across - 5.6) <= 1.25 or abs(across - 10.4) <= 1.25
        return False
    return coverage(size, size, inside)


def gem(size):
    """A cut stone seen from above, white so it takes any colour: four
    facets from bright to dim, a flat table in the middle, a dark setting."""
    centre, unit = size / 2, size / 32

    def shader(x, y):
        dx, dy = x - centre, y - centre
        reach = (abs(dx) + abs(dy)) / unit
        if reach > 13.5:
            return CLEAR
        if reach > 12:
            return (0.10, 0.08, 0.06, 1.0)
        if reach <= 5:
            level = 0.93
        elif dy < 0:
            level = 1.0 if dx < 0 else 0.84
        else:
            level = 0.70 if dx < 0 else 0.52
        # A thin bright line where two facets meet.
        seam = min(abs(dx), abs(dy), abs(reach - 5) * unit) / unit
        level = mix(min(level + 0.14, 1.0), level, smoothstep(0.0, 0.7, seam))
        return (level, level, level, 1.0)
    return paint(size, size, shader)


def bevel(size, radius):
    """A raised plate for buttons, white so it takes any colour: lighter at
    the top, a highlight under the top edge, a darker rim."""
    def shader(x, y):
        depth = -rounded_box_distance(x, y, 0, 0, size, size, radius)
        if depth < 0:
            return CLEAR
        _, ny = box_normal(x, y, size, radius)
        level = mix(0.92, 0.62, y / size)
        if depth < 0.8:
            level *= 0.5
        elif depth < 1.9 and ny < -0.5:
            level = 1.0
        elif depth < 1.9 and ny > 0.5:
            level *= 0.82
        return (level, level, level, 1.0)
    return paint(size, size, shader)


def edge_fine(size, radius):
    """A one-pixel metal line with a soft dark line inside it, white so it
    takes any colour. Lit from the upper left."""
    def shader(x, y):
        depth = -rounded_box_distance(x, y, 0, 0, size, size, radius)
        if depth < 0 or depth >= 2.1:
            return CLEAR
        if depth < 1.1:
            nx, ny = box_normal(x, y, size, radius)
            level = mix(0.58, 1.0, clamp(0.5 + 0.5 * (nx * LIGHT[0] + ny * LIGHT[1])))
            return (level, level, level, 1.0)
        return (0.0, 0.0, 0.0, 0.42)
    return paint(size, size, shader)


def grain(size):
    """Soft cloud and a darker edge, grey: tinted to a dark hide for the
    body of a window."""
    def shader(x, y):
        level = 0.76 + 0.24 * clouds(x / 46, y / 46, 11)
        level += 0.05 * (lattice(int(x), int(y), 5) - 0.5)
        edge = min(x, y, size - x, size - y) / (size / 2)
        level *= mix(0.66, 1.0, smoothstep(0.0, 0.6, edge))
        return (level, level, level, 1.0)
    return paint(size, size, shader, samples=1)


# ---------------------------------------------------------------------------
# Painted pieces
# ---------------------------------------------------------------------------
def parchment(size):
    """The page: warm paper with mottling, a few stains and darker,
    uneven edges. Stretched over the page, so the edges follow it."""
    paper, stained, burnt = (0.905, 0.825, 0.640), (0.80, 0.67, 0.44), (0.52, 0.37, 0.19)

    def shader(x, y):
        shade = 1.0
        shade += 0.14 * (clouds(x / 70, y / 70, 21) - 0.5)
        shade += 0.07 * (clouds(x / 18, y / 18, 37) - 0.5)
        shade += 0.03 * (lattice(int(x), int(y), 3) - 0.5)
        # Long, faint fibres running across the sheet.
        shade += 0.03 * (value_noise(x / 34, y / 1.7, 53) - 0.5)
        colour = mix3(paper, stained, 0.25 * smoothstep(0.56, 0.8, clouds(x / 40 + 9, y / 40 + 3, 71)))
        colour = (colour[0] * shade, colour[1] * shade, colour[2] * shade)
        edge = min(x, y, size - x, size - y) + 12 * (clouds(x / 22, y / 22, 89) - 0.5)
        colour = mix3(colour, burnt, 0.40 * (1 - smoothstep(0.0, 30.0, edge)))
        return (colour[0], colour[1], colour[2], 1.0)
    return paint(size, size, shader, samples=1)


def edge_gold(size, radius):
    """The frame of a window: a dark outline, a rounded gilded ridge, a dark
    line, and a shadow falling onto whatever is inside."""
    def shader(x, y):
        depth = -rounded_box_distance(x, y, 0, 0, size, size, radius)
        if depth < 0 or depth >= 9:
            return CLEAR
        if depth < 1.0:
            return OUTLINE + (1.0,)
        if depth < 3.6:
            nx, ny = box_normal(x, y, size, radius)
            return ridge((depth - 1.0) / 2.6, nx * LIGHT[0] + ny * LIGHT[1]) + (1.0,)
        if depth < 4.6:
            return (0.07, 0.05, 0.03, 0.95)
        return (0.0, 0.0, 0.0, 0.38 * (1 - (depth - 4.6) / 4.4) ** 2)
    return paint(size, size, shader)


def icon_edge(size):
    """The edge of a tracker that wants attention, for the on-screen
    trackers, which are drawn as plainly as the game's own buttons: a black
    pixel, a white pixel that takes the status colour, and a faint dark
    pixel to part it from the icon. Square, so it stays crisp."""
    def shader(x, y):
        depth = min(x, y, size - x, size - y)
        if depth < 1:
            return (0.0, 0.0, 0.0, 1.0)
        if depth < 2:
            return (1.0, 1.0, 1.0, 1.0)
        if depth < 3:
            return (0.0, 0.0, 0.0, 0.45)
        return CLEAR
    return paint(size, size, shader, samples=1)


def ring_thin(size):
    """The ring of a round tracker: a thin white band that takes the status
    colour, a touch lighter at the top, between two dark lines, with a soft
    shadow falling onto the icon."""
    centre, unit = size / 2, size / 64

    def shader(x, y):
        r = math.hypot(x - centre, y - centre) / unit
        if r > 32 or r <= 23:
            return CLEAR
        if r > 30.8 or 26.6 < r <= 27.8:
            return (0.0, 0.0, 0.0, 0.92)
        if r > 27.8:
            level = mix(1.0, 0.84, y / size)
            return (level, level, level, 1.0)
        return (0.0, 0.0, 0.0, 0.38 * ((r - 23) / 3.6) ** 2)
    return paint(size, size, shader)


def ring(size):
    """The surround of a round icon: the same gilded ridge bent into a
    circle, with a shadow falling onto the icon inside it."""
    centre, unit = size / 2, size / 64

    def shader(x, y):
        dx, dy = x - centre, y - centre
        r = math.hypot(dx, dy) / unit
        if r > 31 or r <= 20.5:
            return CLEAR
        if r > 30:
            return OUTLINE + (1.0,)
        if r > 25.6:
            length = math.hypot(dx, dy) or 1.0
            facing = dx / length * LIGHT[0] + dy / length * LIGHT[1]
            return ridge((30 - r) / 4.4, facing) + (1.0,)
        if r > 24.6:
            return (0.07, 0.05, 0.03, 0.95)
        return (0.0, 0.0, 0.0, 0.5 * ((r - 20.5) / 4.1) ** 2)
    return paint(size, size, shader)


def socket(size, radius):
    """A well cut into the surface, for the things a control slides or sits
    in: dark, shaded under its upper lip, with a faint light on the lower."""
    def shader(x, y):
        depth = -rounded_box_distance(x, y, 0, 0, size, size, radius)
        if depth < 0:
            return CLEAR
        if depth < 1.0:
            nx, ny = box_normal(x, y, size, radius)
            facing = nx * LIGHT[0] + ny * LIGHT[1]
            if facing > 0:
                return (0.0, 0.0, 0.0, 0.85)
            return (1.0, 0.92, 0.75, 0.34)
        level = 1 - 0.5 * clamp(1 - (y - 1) / 5)
        return (0.085 * level, 0.065 * level, 0.05 * level, 0.90)
    return paint(size, size, shader)


def corner(size):
    """The ornament in a corner, drawn for the upper left: a small cut stud,
    a stroke tapering along each edge, and a short curl between them. The
    other three corners show it mirrored."""
    unit = size / 64
    stud = 9.0

    def metal(lit):
        return mix3(GOLD_DARK, GOLD_LIGHT, clamp(lit))

    def stroke(along, across):
        """One tapering stroke; `along` from the stud outwards, in units."""
        if along < 15 or along > 60:
            return CLEAR
        half = mix(1.25, 0.35, (along - 15) / 45)
        if abs(across) > half:
            return CLEAR
        fade = 1 - smoothstep(46, 60, along)
        return metal(0.78 if across < 0 else 0.3) + (fade,)

    def shader(x, y):
        ux, uy = x / unit, y / unit
        pixel = CLEAR
        pixel = over(pixel, stroke(ux, uy - stud))
        pixel = over(pixel, stroke(uy, ux - stud))
        # The curl: a quarter ring turned towards the middle of the panel.
        if ux > stud and uy > stud:
            r = math.hypot(ux - stud, uy - stud)
            if abs(r - 12) <= 0.75:
                angle = math.atan2(uy - stud, ux - stud) / (math.pi / 2)
                pixel = over(pixel, metal(0.75 - 0.4 * angle) + (math.sin(math.pi * angle) ** 0.5,))
        # The stud, a small cut stone of the same metal.
        dx, dy = ux - stud, uy - stud
        reach = abs(dx) + abs(dy)
        if reach <= 6:
            if reach > 4.8:
                pixel = over(pixel, OUTLINE + (1.0,))
            else:
                facet = (1.0 if dx < 0 else 0.72) if dy < 0 else (0.5 if dx < 0 else 0.22)
                pixel = over(pixel, mix3(metal(facet), GOLD_PALE, 0.5 if reach < 1.6 else 0.0) + (1.0,))
        return pixel
    return paint(size, size, shader)


def main():
    os.makedirs(OUT, exist_ok=True)
    # White shapes, tinted by the addon.
    write_tga("Round2.tga", rounded(8, 2))       # tracks, scroll bars
    write_tga("Round4.tga", rounded(16, 4))      # washes, badges
    write_tga("Circle.tga", circle(64))          # dots
    write_tga("Shadow.tga", shadow(64, 24, 6, 24))  # window shadow, slice margins 30
    write_tga("Check.tga", check(32))            # the tick in a tick box
    write_tga("Gem.tga", gem(32))                # slider thumbs, markers, theme stones
    write_tga("Speaker.tga", speaker(32))        # the button that plays a sound
    write_tga("Bevel.tga", bevel(32, 3))         # buttons, the chosen segment; margins 8
    write_tga("EdgeFine.tga", edge_fine(32, 3))  # outline of panels and buttons; margins 8
    write_tga("Grain.tga", grain(256))           # the dark body of a window
    write_tga("IconEdge.tga", icon_edge(16))     # edge of a tracker that wants attention; margins 4
    write_tga("RingThin.tga", ring_thin(64))     # ring of a round tracker
    # Painted pieces.
    write_tga("Parchment.tga", parchment(256))   # the page
    write_tga("EdgeGold.tga", edge_gold(64, 6))  # window frame; margins 16
    write_tga("Ring.tga", ring(64))              # surround of a round icon
    write_tga("Socket.tga", socket(32, 3))       # wells for controls; margins 8
    write_tga("Corner.tga", corner(64))          # corner ornament


if __name__ == "__main__":
    main()
