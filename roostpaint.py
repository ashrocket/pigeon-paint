#!/usr/bin/env python3
"""Pigeon Paint — MS Paint-style controller for the Roost scratchpad.

Draw here with real tools (pencil, line, rectangle, ellipse, eraser, undo)
using the exact Roost palette, then replay your drawing onto the actual
Roost scratchpad with precise synthetic mouse strokes (see replay.py).

No AI, no generative anything: every stroke is yours.

Usage:  python3 roostpaint.py
Output: a .rpaint.json stroke file via File > Save (then see replay.py)
"""
import json
import math
import tkinter as tk
from tkinter import filedialog, messagebox

PALETTE = {  # the six Roost scratchpad swatches
    "black": "#111111", "white": "#ffffff", "red": "#d2413c",
    "blue": "#4583d6", "green": "#5d9e58", "yellow": "#e7b63c",
}
SIZE = 530          # logical canvas (matches a 2x Roost scratchpad)
THICK, THIN = 14, 5  # stroke widths at SIZE resolution


class RoostPaint:
    def __init__(self, root):
        self.root = root
        root.title("Pigeon Paint — Roost scratchpad controller")
        self.color, self.mode, self.tool = "black", "thick", "pencil"
        self.strokes = []      # [(color, mode, [(u,v)...]), ...] normalized
        self.current = None
        self.start = None
        self.preview = None

        bar = tk.Frame(root); bar.pack(fill="x")
        for t in ("pencil", "line", "rect", "ellipse", "eraser"):
            tk.Button(bar, text=t, command=lambda t=t: self.set_tool(t)).pack(side="left")
        tk.Button(bar, text="undo", command=self.undo).pack(side="left", padx=(8, 0))
        for name, hexv in PALETTE.items():
            tk.Button(bar, bg=hexv, width=2, command=lambda n=name: self.set_color(n)).pack(side="left")
        self.width_btn = tk.Button(bar, text="thick", command=self.toggle_width)
        self.width_btn.pack(side="left", padx=(8, 0))
        tk.Button(bar, text="save", command=self.save).pack(side="right")
        tk.Button(bar, text="open", command=self.load).pack(side="right")
        tk.Button(bar, text="clear", command=self.clear).pack(side="right")

        self.cv = tk.Canvas(root, width=SIZE, height=SIZE, bg="white", cursor="crosshair")
        self.cv.pack()
        self.cv.bind("<ButtonPress-1>", self.down)
        self.cv.bind("<B1-Motion>", self.move)
        self.cv.bind("<ButtonRelease-1>", self.up)

    # --- tool state -------------------------------------------------------
    def set_tool(self, t): self.tool = t
    def set_color(self, c): self.color = c
    def toggle_width(self):
        self.mode = "thin" if self.mode == "thick" else "thick"
        self.width_btn.config(text=self.mode)

    def w(self): return THICK if self.mode == "thick" else THIN
    def col(self): return PALETTE["white" if self.tool == "eraser" else self.color]

    # --- drawing ----------------------------------------------------------
    def down(self, e):
        self.start = (e.x, e.y)
        self.current = [(e.x, e.y)]

    def move(self, e):
        if self.tool in ("pencil", "eraser"):
            x0, y0 = self.current[-1]
            if abs(e.x - x0) + abs(e.y - y0) >= 3:
                self.cv.create_line(x0, y0, e.x, e.y, fill=self.col(), width=self.w(),
                                    capstyle="round", joinstyle="round", tags="ink")
                self.current.append((e.x, e.y))
        else:
            if self.preview: self.cv.delete(self.preview)
            x0, y0 = self.start
            if self.tool == "line":
                self.preview = self.cv.create_line(x0, y0, e.x, e.y, fill=self.col(), width=self.w(), capstyle="round")
            elif self.tool == "rect":
                self.preview = self.cv.create_rectangle(x0, y0, e.x, e.y, outline=self.col(), width=self.w())
            else:
                self.preview = self.cv.create_oval(x0, y0, e.x, e.y, outline=self.col(), width=self.w())

    def up(self, e):
        x0, y0 = self.start
        color = "white" if self.tool == "eraser" else self.color
        if self.tool in ("pencil", "eraser"):
            pts = self.current if len(self.current) > 1 else [(x0, y0), (x0 + 1, y0)]
        elif self.tool == "line":
            pts = [(x0, y0), (e.x, e.y)]
        elif self.tool == "rect":
            pts = [(x0, y0), (e.x, y0), (e.x, e.y), (x0, e.y), (x0, y0)]
        else:  # ellipse approximated by 24 segments
            cx, cy, rx, ry = (x0 + e.x) / 2, (y0 + e.y) / 2, abs(e.x - x0) / 2, abs(e.y - y0) / 2
            pts = [(cx + rx * math.cos(2 * math.pi * i / 24), cy + ry * math.sin(2 * math.pi * i / 24)) for i in range(25)]
        if self.preview: self.cv.delete(self.preview); self.preview = None
        self.render_stroke(color, self.mode, pts)
        self.strokes.append((color, self.mode, [(round(x / SIZE, 4), round(y / SIZE, 4)) for x, y in pts]))
        self.current = None

    def render_stroke(self, color, mode, pts):
        w = THICK if mode == "thick" else THIN
        flat = [c for p in pts for c in p]
        if len(flat) >= 4:
            self.cv.create_line(*flat, fill=PALETTE[color], width=w, capstyle="round", joinstyle="round", tags="ink")

    def redraw(self):
        self.cv.delete("ink")
        for color, mode, pts in self.strokes:
            self.render_stroke(color, mode, [(u * SIZE, v * SIZE) for u, v in pts])

    def undo(self):
        if self.strokes: self.strokes.pop(); self.redraw()

    def clear(self):
        if messagebox.askyesno("clear", "Erase everything?"):
            self.strokes = []; self.redraw()

    # --- io -----------------------------------------------------------------
    def save(self):
        path = filedialog.asksaveasfilename(defaultextension=".rpaint.json")
        if path:
            json.dump({"version": 1, "strokes": self.strokes}, open(path, "w"))
            messagebox.showinfo("saved", f"Saved {len(self.strokes)} strokes.\nReplay onto Roost with:\n  python3 replay.py {path}")

    def load(self):
        path = filedialog.askopenfilename(filetypes=[("RoostPaint", "*.rpaint.json")])
        if path:
            self.strokes = [tuple((s[0], s[1], [tuple(p) for p in s[2]])) for s in json.load(open(path))["strokes"]]
            self.redraw()


if __name__ == "__main__":
    root = tk.Tk()
    RoostPaint(root)
    root.mainloop()
