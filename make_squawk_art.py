#!/usr/bin/env python3
"""Generate squawk_announce.rpaint.json — a parrot yelling SQUAWK!

Palette: black, white, red, blue, green, yellow. Strokes are
[color, "thick"|"thin", [[u,v], ...]] in normalized 0-1 canvas coords.
"""
import json
import math

strokes = []


def line(color, mode, pts):
    strokes.append([color, mode, [[round(u, 4), round(v, 4)] for u, v in pts]])


def arc(color, mode, cx, cy, rx, ry, a0, a1, n=36):
    pts = [(cx + rx * math.cos(a0 + (a1 - a0) * i / n),
            cy + ry * math.sin(a0 + (a1 - a0) * i / n)) for i in range(n + 1)]
    line(color, mode, pts)


# ---- "SQUAWK!" block letters across the top (y 0.06-0.20) ----
def seg_letter(ch, x, w, y0=0.06, y1=0.20):
    m = (y0 + y1) / 2
    L = {  # polylines per letter, in letter-local 0-1 coords
        "S": [[(1, 0), (0, 0), (0, 0.5), (1, 0.5), (1, 1), (0, 1)]],
        "Q": [[(0, 0), (1, 0), (1, 1), (0, 1), (0, 0)], [(0.6, 0.7), (1.1, 1.15)]],
        "U": [[(0, 0), (0, 1), (1, 1), (1, 0)]],
        "A": [[(0, 1), (0.5, 0), (1, 1)], [(0.25, 0.55), (0.75, 0.55)]],
        "W": [[(0, 0), (0.2, 1), (0.5, 0.45), (0.8, 1), (1, 0)]],
        "K": [[(0, 0), (0, 1)], [(1, 0), (0, 0.5), (1, 1)]],
        "!": [[(0.5, 0), (0.5, 0.65)], [(0.5, 0.85), (0.5, 1)]],
    }
    for poly in L[ch]:
        line("red", "thick", [(x + u * w, y0 + v * (y1 - y0)) for u, v in poly])


x = 0.13
for ch in "SQUAWK!":
    seg_letter(ch, x, 0.075 if ch != "!" else 0.03)
    x += 0.105 if ch != "!" else 0.05

# ---- parrot, centered lower-left ----
# body (green oval) — a few concentric passes so it reads as filled-ish
for k, (rx, ry) in enumerate([(0.10, 0.16), (0.075, 0.12), (0.05, 0.08)]):
    arc("green", "thick", 0.40, 0.62, rx, ry, -math.pi / 2, 3 * math.pi / 2)
# head (green circle, overlapping top of body)
arc("green", "thick", 0.46, 0.40, 0.085, 0.085, 0, 2 * math.pi)
arc("green", "thick", 0.46, 0.40, 0.055, 0.055, 0, 2 * math.pi)
# eye: white ring + black pupil
arc("white", "thin", 0.485, 0.375, 0.022, 0.022, 0, 2 * math.pi)
arc("black", "thin", 0.487, 0.377, 0.009, 0.009, 0, 2 * math.pi)
# beak (yellow hook, open — it's mid-squawk)
line("yellow", "thick", [(0.535, 0.36), (0.62, 0.33), (0.60, 0.40), (0.545, 0.41)])
line("yellow", "thick", [(0.545, 0.43), (0.61, 0.46), (0.55, 0.48)])
# wing (blue arcs over the body)
arc("blue", "thick", 0.36, 0.60, 0.075, 0.115, -math.pi / 2.2, math.pi / 1.6)
arc("blue", "thin", 0.36, 0.60, 0.05, 0.08, -math.pi / 2.2, math.pi / 1.6)
# tail feathers (red / yellow / blue), flaring down-left
line("red", "thick", [(0.345, 0.76), (0.22, 0.93)])
line("yellow", "thick", [(0.375, 0.775), (0.30, 0.96)])
line("blue", "thick", [(0.41, 0.78), (0.38, 0.97)])
# feet (black) on a branch
line("black", "thin", [(0.38, 0.78), (0.38, 0.83)])
line("black", "thin", [(0.44, 0.78), (0.44, 0.83)])
line("black", "thick", [(0.28, 0.84), (0.56, 0.84)])
# sound waves from the beak (black arcs, getting bigger)
for i, r in enumerate([0.05, 0.09, 0.13]):
    arc("black", "thin", 0.64, 0.40, r, r * 1.15, -math.pi / 3.2, math.pi / 3.2)

out = "squawk_announce.rpaint.json"
json.dump({"strokes": strokes}, open(out, "w"))
print(f"wrote {out}: {len(strokes)} strokes")
