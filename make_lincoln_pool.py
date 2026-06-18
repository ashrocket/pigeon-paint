#!/usr/bin/env python3
"""Generate lincoln_pool.rpaint.json — aerial sketch of the Lincoln Reflecting Pool."""
import json
import math

strokes = []

def line(color, mode, pts):
    strokes.append([color, mode, [[round(u, 4), round(v, 4)] for u, v in pts]])

# Sky — short blue lines top-left and top-right (matching gallery bird style)
line("blue", "thin", [(0.05, 0.04), (0.28, 0.04)])
line("blue", "thin", [(0.72, 0.03), (0.93, 0.03)])

# Lincoln Memorial — rectangle + columns at top center
# Pediment / roof line
line("black", "thick", [(0.24, 0.07), (0.76, 0.07)])
# Building outline
line("black", "thick", [(0.27, 0.08), (0.73, 0.08),
                         (0.73, 0.17), (0.27, 0.17), (0.27, 0.08)])
# Columns — thin verticals across front
for cx in [0.31, 0.37, 0.43, 0.50, 0.57, 0.63, 0.69]:
    line("black", "thin", [(cx, 0.08), (cx, 0.17)])

# Reflecting pool — thin trapezoid, slightly wider at near (south) end
# Outline: narrowing slightly toward the Memorial
line("blue", "thick", [
    (0.38, 0.18), (0.62, 0.18),   # top edge (near Memorial)
    (0.65, 0.86), (0.35, 0.86),   # bottom edge (near viewer)
    (0.38, 0.18)                   # close
])

# Pool fill — horizontal blue lines, spaced to read as water
y = 0.21
while y < 0.85:
    t = (y - 0.18) / (0.86 - 0.18)
    xl = 0.38 + t * (0.35 - 0.38)
    xr = 0.62 + t * (0.65 - 0.62)
    line("blue", "thin", [(xl + 0.01, y), (xr - 0.01, y)])
    y += 0.04

# Trees — left bank (lumpy green masses like the gallery birds use for ground)
for y in [0.22, 0.34, 0.46, 0.58, 0.70, 0.80]:
    pts = [(0.04, y), (0.10, y - 0.03), (0.16, y + 0.02),
           (0.22, y - 0.02), (0.30, y + 0.01), (0.34, y)]
    line("green", "thick", pts)

# Trees — right bank
for y in [0.22, 0.34, 0.46, 0.58, 0.70, 0.80]:
    pts = [(0.66, y), (0.70, y + 0.01), (0.76, y - 0.02),
           (0.82, y + 0.02), (0.88, y - 0.03), (0.96, y)]
    line("green", "thick", pts)

# Ground — green base lines
line("green", "thin", [(0.0, 0.88), (0.34, 0.88)])
line("green", "thin", [(0.66, 0.88), (1.0, 0.88)])

out = "lincoln_pool.rpaint.json"
json.dump({"version": 1, "strokes": strokes}, open(out, "w"))
print(f"wrote {out}: {len(strokes)} strokes")
