#!/usr/bin/env python3
"""Pigeon Paint — MS Paint-style controller for the Roost scratchpad.

Draw here with real tools (pencil, line, rectangle, ellipse, eraser, undo)
using the exact Roost palette, then replay your drawing onto the actual
Roost scratchpad with precise synthetic mouse strokes (see replay.py).

No AI, no generative anything: every stroke is yours.

Usage:  python3 roostpaint.py
Output: a .rpaint.json stroke file via File > Save (then see replay.py)

Headless PNG export (no display needed):
  python3 roostpaint.py --export drawing.rpaint.json [output.png]
  (requires: pip3 install pillow)

Self-test (no display, outputs selftest.png):
  python3 roostpaint.py --selftest

Keyboard shortcuts:
  p  pencil    l  line    r  rect    o  ellipse    e  eraser
  f  toggle fill (for rect / ellipse)
  t  toggle thick / thin
  1–6  select color (black  white  red  blue  green  yellow)
  Shift+drag  constrained shape (square, circle, 45° line)
  = / +  zoom in      -  zoom out      0  reset zoom 100%
  Ctrl+scroll  zoom (anchored on cursor)
  Middle-button drag  pan     Space+drag  pan
  Ctrl-Z  undo (removes entire stroke group — outline + fill together)
"""
import json
import math
import sys

try:
    from PIL import Image, ImageDraw
    _HAS_PIL = True
except ImportError:
    _HAS_PIL = False

PALETTE = {  # the six Roost scratchpad swatches (order = 1–6 key assignment)
    "black": "#111111", "white": "#ffffff", "red": "#d2413c",
    "blue": "#4583d6", "green": "#5d9e58", "yellow": "#e7b63c",
}
PALETTE_KEYS = list(PALETTE.keys())
SIZE = 530          # logical canvas size (matches a 2x Roost scratchpad)
THICK, THIN = 14, 5  # baseline stroke widths at 1× zoom


# ---------------------------------------------------------------------------
# Pure geometry — no tkinter, testable headlessly
# ---------------------------------------------------------------------------

def ellipse_pts(x0, y0, x1, y1, n=36):
    """Return polyline approximating the ellipse defined by bounding box."""
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    rx, ry = abs(x1 - x0) / 2, abs(y1 - y0) / 2
    return [(cx + rx * math.cos(2 * math.pi * i / n),
             cy + ry * math.sin(2 * math.pi * i / n)) for i in range(n + 1)]


def scribble_fill_rect(x0, y0, x1, y1, spacing):
    """Horizontal lines filling a rectangle — replay-safe fill."""
    lx, rx_val = min(x0, x1), max(x0, x1)
    ty, by = min(y0, y1), max(y0, y1)
    lines = []
    y = ty + spacing * 0.5
    while y < by:
        lines.append([(lx, y), (rx_val, y)])
        y += spacing
    return lines


def scribble_fill_ellipse(x0, y0, x1, y1, spacing):
    """Horizontal chords filling an ellipse — replay-safe fill."""
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    rx, ry = abs(x1 - x0) / 2, abs(y1 - y0) / 2
    if rx < 1 or ry < 1:
        return []
    lines = []
    y = cy - ry + spacing * 0.5
    while y < cy + ry:
        dy = y - cy
        if abs(dy) < ry:
            dx = rx * math.sqrt(max(0.0, 1.0 - (dy / ry) ** 2))
            lines.append([(cx - dx, y), (cx + dx, y)])
        y += spacing
    return lines


def constrain_shape(x0, y0, x1, y1, tool):
    """Apply Shift constraint: square/circle or 45° snap for lines."""
    dx, dy = x1 - x0, y1 - y0
    if tool == "line":
        angle = math.atan2(dy, dx)
        snapped = round(angle / (math.pi / 4)) * (math.pi / 4)
        dist = math.hypot(dx, dy)
        return x0 + dist * math.cos(snapped), y0 + dist * math.sin(snapped)
    else:  # rect / ellipse → square / circle
        side = min(abs(dx), abs(dy))
        return x0 + math.copysign(side, dx), y0 + math.copysign(side, dy)


# ---------------------------------------------------------------------------
# Headless rendering
# ---------------------------------------------------------------------------

def render_strokes_to_png(strokes, size=SIZE):
    """Return a PIL Image of the given strokes (list of (color, mode, pts_norm))."""
    if not _HAS_PIL:
        raise RuntimeError("Pillow required: pip3 install pillow")
    img = Image.new("RGB", (size, size), "#ffffff")
    draw = ImageDraw.Draw(img)
    for color, mode, pts in strokes:
        px = [(round(u * size), round(v * size)) for u, v in pts]
        w = THICK if mode == "thick" else THIN
        hex_color = PALETTE[color]
        if len(px) >= 2:
            try:
                draw.line(px, fill=hex_color, width=w, joint="curve")
            except TypeError:  # Pillow < 5.3 lacks joint=
                draw.line(px, fill=hex_color, width=w)
        elif px:
            x, y = px[0]
            r = w // 2
            draw.ellipse([x - r, y - r, x + r, y + r], fill=hex_color)
    return img


# ---------------------------------------------------------------------------
# GUI
# ---------------------------------------------------------------------------

class RoostPaint:
    ZOOM_MIN = 0.25
    ZOOM_MAX = 8.0

    def __init__(self, root):
        self.root = root
        root.title("Pigeon Paint — Roost scratchpad controller")

        self.color = "black"
        self.mode = "thick"
        self.tool = "pencil"
        self.filled = False        # fill toggle: scribble-fill rect/ellipse
        self.view_scale = 1.0      # zoom factor (1 = SIZE×SIZE on canvas)
        self.strokes = []          # [(color, mode, pts_norm), ...]
        self.undo_groups = []      # number of strokes per logical action

        self.current = None        # canvas-space pts accumulating for pencil/eraser
        self.start = None          # canvas-space start point for shape tools
        self.preview = None        # canvas item ID for live shape preview
        self._space_held = False   # Space+drag pan mode

        self._build_toolbar(root)
        self._build_canvas(root)
        self._build_statusbar(root)
        self._bind_keys(root)

    # -----------------------------------------------------------------------
    # UI construction
    # -----------------------------------------------------------------------

    def _build_toolbar(self, root):
        bar = tk.Frame(root)
        bar.pack(fill="x", padx=2, pady=2)

        self.tool_btns = {}
        for t in ("pencil", "line", "rect", "ellipse", "eraser"):
            btn = tk.Button(bar, text=t,
                            relief="sunken" if t == self.tool else "raised",
                            command=lambda t=t: self.set_tool(t))
            btn.pack(side="left")
            self.tool_btns[t] = btn

        self.fill_btn = tk.Button(bar, text="fill", relief="raised",
                                  command=self.toggle_fill)
        self.fill_btn.pack(side="left", padx=(4, 0))

        tk.Button(bar, text="undo", command=self.undo).pack(side="left", padx=(8, 0))

        self.color_btns = {}
        for name, hexv in PALETTE.items():
            btn = tk.Button(bar, bg=hexv, width=2,
                            relief="sunken" if name == self.color else "raised",
                            command=lambda n=name: self.set_color(n))
            btn.pack(side="left")
            self.color_btns[name] = btn

        self.width_btn = tk.Button(bar, text="thick", command=self.toggle_width)
        self.width_btn.pack(side="left", padx=(8, 0))

        tk.Button(bar, text="clear",      command=self.clear).pack(side="right")
        tk.Button(bar, text="open",       command=self.load).pack(side="right")
        tk.Button(bar, text="save",       command=self.save).pack(side="right")
        tk.Button(bar, text="export PNG", command=self.export_png).pack(side="right", padx=(0, 4))

    def _build_canvas(self, root):
        frame = tk.Frame(root)
        frame.pack(fill="both", expand=True)

        self.hbar = tk.Scrollbar(frame, orient="horizontal")
        self.vbar = tk.Scrollbar(frame, orient="vertical")
        self.hbar.pack(side="bottom", fill="x")
        self.vbar.pack(side="right",  fill="y")

        self.cv = tk.Canvas(frame, width=600, height=600, bg="white",
                            cursor="crosshair",
                            xscrollcommand=self.hbar.set,
                            yscrollcommand=self.vbar.set)
        self.cv.pack(side="left", fill="both", expand=True)
        self.hbar.config(command=self.cv.xview)
        self.vbar.config(command=self.cv.yview)
        self._refresh_scroll_region()

        # Drawing
        self.cv.bind("<ButtonPress-1>",   self.down)
        self.cv.bind("<B1-Motion>",        self.move)
        self.cv.bind("<ButtonRelease-1>", self.up)

        # Pan: middle button or right button
        self.cv.bind("<ButtonPress-2>",   lambda e: self.cv.scan_mark(e.x, e.y))
        self.cv.bind("<B2-Motion>",        lambda e: self.cv.scan_dragto(e.x, e.y, gain=1))
        self.cv.bind("<ButtonPress-3>",   lambda e: self.cv.scan_mark(e.x, e.y))
        self.cv.bind("<B3-Motion>",        lambda e: self.cv.scan_dragto(e.x, e.y, gain=1))

        # Zoom: Ctrl+scroll (Windows/Linux) and macOS (state & 0x4 check)
        self.cv.bind("<MouseWheel>",         self.on_scroll)
        self.cv.bind("<Control-MouseWheel>", lambda e: self.zoom_by(
            1.15 if e.delta > 0 else 1 / 1.15, e))

    def _build_statusbar(self, root):
        self.status_var = tk.StringVar()
        tk.Label(root, textvariable=self.status_var, anchor="w",
                 font=("TkSmallCaptionFont",), pady=2, padx=6).pack(fill="x")
        self.update_status()

    def _bind_keys(self, root):
        root.bind("p",           lambda e: self.set_tool("pencil"))
        root.bind("l",           lambda e: self.set_tool("line"))
        root.bind("r",           lambda e: self.set_tool("rect"))
        root.bind("o",           lambda e: self.set_tool("ellipse"))
        root.bind("e",           lambda e: self.set_tool("eraser"))
        root.bind("f",           lambda e: self.toggle_fill())
        root.bind("t",           lambda e: self.toggle_width())
        root.bind("<Control-z>", lambda e: self.undo())
        root.bind("=",           lambda e: self.zoom_by(1.25))
        root.bind("+",           lambda e: self.zoom_by(1.25))
        root.bind("-",           lambda e: self.zoom_by(1 / 1.25))
        root.bind("0",           lambda e: self.zoom_reset())

        root.bind("<KeyPress-space>",   self._space_press)
        root.bind("<KeyRelease-space>", self._space_release)

        for i, name in enumerate(PALETTE_KEYS, 1):
            root.bind(str(i), lambda e, n=name: self.set_color(n))

    # -----------------------------------------------------------------------
    # Tool / color / mode state
    # -----------------------------------------------------------------------

    def set_tool(self, t):
        self.tool = t
        for name, btn in self.tool_btns.items():
            btn.config(relief="sunken" if name == t else "raised")
        self.update_status()

    def set_color(self, c):
        self.color = c
        for name, btn in self.color_btns.items():
            btn.config(relief="sunken" if name == c else "raised")
        self.update_status()

    def toggle_fill(self):
        self.filled = not self.filled
        self.fill_btn.config(relief="sunken" if self.filled else "raised")
        self.update_status()

    def toggle_width(self):
        self.mode = "thin" if self.mode == "thick" else "thick"
        self.width_btn.config(text=self.mode)
        self.update_status()

    def update_status(self):
        fill_s = "+fill" if self.filled and self.tool in ("rect", "ellipse") else ""
        n = len(self.strokes)
        self.status_var.set(
            f"{self.tool}{fill_s} · {self.mode} · {self.color} · "
            f"{n} stroke{'s' if n != 1 else ''} · zoom {self.view_scale:.0%}  "
            f"[p l r o e · f · t · 1–6 · Shift=constrain · = - 0 · Ctrl-Z]"
        )

    # -----------------------------------------------------------------------
    # Zoom / pan / Space+drag
    # -----------------------------------------------------------------------

    @property
    def disp_size(self):
        return SIZE * self.view_scale

    def _refresh_scroll_region(self):
        ds = round(self.disp_size)
        self.cv.config(scrollregion=(0, 0, ds, ds))

    def zoom_by(self, factor, event=None):
        old_disp = self.disp_size
        # Capture canvas point under cursor before zooming
        if event is not None:
            canvas_x = self.cv.canvasx(event.x)
            canvas_y = self.cv.canvasy(event.y)

        new_scale = max(self.ZOOM_MIN, min(self.ZOOM_MAX, self.view_scale * factor))
        if new_scale == self.view_scale:
            return
        self.view_scale = new_scale
        new_disp = self.disp_size

        self._refresh_scroll_region()
        self.redraw()

        # Anchor the canvas point under the cursor after zoom
        if event is not None:
            new_canvas_x = canvas_x * (new_disp / old_disp)
            new_canvas_y = canvas_y * (new_disp / old_disp)
            self.cv.xview_moveto(max(0.0, (new_canvas_x - event.x) / new_disp))
            self.cv.yview_moveto(max(0.0, (new_canvas_y - event.y) / new_disp))

        self.update_status()

    def zoom_reset(self):
        self.view_scale = 1.0
        self._refresh_scroll_region()
        self.redraw()
        self.update_status()

    def on_scroll(self, event):
        if event.state & 0x4:  # Ctrl held → zoom
            self.zoom_by(1.15 if event.delta > 0 else 1 / 1.15, event)
        else:
            self.cv.yview_scroll(-1 if event.delta > 0 else 1, "units")

    def _space_press(self, event):
        self._space_held = True
        self.cv.config(cursor="fleur")

    def _space_release(self, event):
        self._space_held = False
        self.cv.config(cursor="crosshair")

    # -----------------------------------------------------------------------
    # Coordinate helpers
    # -----------------------------------------------------------------------

    def canvas_xy(self, event):
        """Screen-relative event → canvas coordinates (corrects for scroll)."""
        return self.cv.canvasx(event.x), self.cv.canvasy(event.y)

    def to_norm(self, cx, cy):
        ds = self.disp_size
        return round(cx / ds, 4), round(cy / ds, 4)

    def to_canvas(self, nx, ny):
        ds = self.disp_size
        return nx * ds, ny * ds

    def stroke_w(self):
        return max(1, round((THICK if self.mode == "thick" else THIN) * self.view_scale))

    def ink_color(self):
        return PALETTE["white" if self.tool == "eraser" else self.color]

    # -----------------------------------------------------------------------
    # Drawing events
    # -----------------------------------------------------------------------

    def down(self, e):
        cx, cy = self.canvas_xy(e)
        if self._space_held:
            self.cv.scan_mark(e.x, e.y)
            return
        self.start = (cx, cy)
        self.current = [(cx, cy)]

    def move(self, e):
        if self._space_held:
            self.cv.scan_dragto(e.x, e.y, gain=1)
            return
        cx, cy = self.canvas_xy(e)
        if self.tool in ("pencil", "eraser"):
            x0, y0 = self.current[-1]
            if abs(cx - x0) + abs(cy - y0) >= max(3, 3 * self.view_scale):
                self.cv.create_line(x0, y0, cx, cy, fill=self.ink_color(),
                                    width=self.stroke_w(),
                                    capstyle="round", joinstyle="round", tags="ink")
                self.current.append((cx, cy))
        else:
            if self.preview:
                self.cv.delete(self.preview)
            x0, y0 = self.start
            shifted = bool(e.state & 0x1)
            if self.tool in ("line", "rect", "ellipse"):
                cx, cy = constrain_shape(x0, y0, cx, cy, self.tool) if shifted else (cx, cy)
            if self.tool == "line":
                self.preview = self.cv.create_line(x0, y0, cx, cy, fill=self.ink_color(),
                                                   width=self.stroke_w(), capstyle="round")
            elif self.tool == "rect":
                self.preview = self.cv.create_rectangle(x0, y0, cx, cy,
                                                        outline=self.ink_color(), width=self.stroke_w())
            else:  # ellipse
                self.preview = self.cv.create_oval(x0, y0, cx, cy,
                                                   outline=self.ink_color(), width=self.stroke_w())

    def up(self, e):
        if self._space_held or self.start is None:
            return
        cx, cy = self.canvas_xy(e)
        x0, y0 = self.start
        shifted = bool(e.state & 0x1)
        color = "white" if self.tool == "eraser" else self.color
        spacing = THIN * self.view_scale  # fill line spacing in canvas px → THIN/SIZE normalized

        new_strokes = []

        if self.tool in ("pencil", "eraser"):
            pts = self.current if len(self.current) > 1 else [(x0, y0), (x0 + 1, y0)]
            new_strokes.append((color, self.mode, [self.to_norm(x, y) for x, y in pts]))

        elif self.tool == "line":
            if shifted:
                cx, cy = constrain_shape(x0, y0, cx, cy, "line")
            new_strokes.append((color, self.mode, [self.to_norm(x0, y0), self.to_norm(cx, cy)]))

        elif self.tool == "rect":
            if shifted:
                cx, cy = constrain_shape(x0, y0, cx, cy, "rect")
            new_strokes.append((color, self.mode, [
                self.to_norm(x0, y0), self.to_norm(cx, y0),
                self.to_norm(cx, cy), self.to_norm(x0, cy), self.to_norm(x0, y0),
            ]))
            if self.filled:
                for line_pts in scribble_fill_rect(x0, y0, cx, cy, spacing):
                    new_strokes.append((color, "thin",
                                        [self.to_norm(p[0], p[1]) for p in line_pts]))

        else:  # ellipse
            if shifted:
                cx, cy = constrain_shape(x0, y0, cx, cy, "ellipse")
            raw_pts = ellipse_pts(x0, y0, cx, cy)
            new_strokes.append((color, self.mode, [self.to_norm(x, y) for x, y in raw_pts]))
            if self.filled:
                for line_pts in scribble_fill_ellipse(x0, y0, cx, cy, spacing):
                    new_strokes.append((color, "thin",
                                        [self.to_norm(p[0], p[1]) for p in line_pts]))

        if self.preview:
            self.cv.delete(self.preview)
            self.preview = None

        for stroke in new_strokes:
            self._render_stroke(*stroke)

        self.strokes.extend(new_strokes)
        self.undo_groups.append(len(new_strokes))  # group: undo removes all at once
        self.current = None
        self.update_status()

    # -----------------------------------------------------------------------
    # Rendering
    # -----------------------------------------------------------------------

    def _render_stroke(self, color, mode, pts_norm):
        """Draw one stroke on the canvas (normalized → canvas coords)."""
        w = max(1, round((THICK if mode == "thick" else THIN) * self.view_scale))
        flat = [c for nx, ny in pts_norm for c in self.to_canvas(nx, ny)]
        if len(flat) >= 4:
            self.cv.create_line(*flat, fill=PALETTE[color], width=w,
                                capstyle="round", joinstyle="round", tags="ink")

    def redraw(self):
        self.cv.delete("ink")
        for stroke in self.strokes:
            self._render_stroke(*stroke)

    # -----------------------------------------------------------------------
    # Undo / clear
    # -----------------------------------------------------------------------

    def undo(self):
        """Remove the last logical action (outline + fill together)."""
        if not self.undo_groups:
            return
        n = self.undo_groups.pop()
        del self.strokes[-n:]
        self.redraw()
        self.update_status()

    def clear(self):
        if messagebox.askyesno("clear", "Erase everything?"):
            self.strokes = []
            self.undo_groups = []
            self.redraw()
            self.update_status()

    # -----------------------------------------------------------------------
    # PNG export
    # -----------------------------------------------------------------------

    def export_png(self):
        if not _HAS_PIL:
            messagebox.showinfo("Pillow required",
                "PNG export needs Pillow:\n\n  pip3 install pillow\n\nThen try again.")
            return
        img = render_strokes_to_png(self.strokes)
        path = filedialog.asksaveasfilename(defaultextension=".png",
                                            filetypes=[("PNG image", "*.png")])
        if path:
            img.save(path)
            messagebox.showinfo("Saved", f"PNG saved:\n{path}")

    # -----------------------------------------------------------------------
    # File I/O
    # -----------------------------------------------------------------------

    def save(self):
        path = filedialog.asksaveasfilename(defaultextension=".rpaint.json",
                                            filetypes=[("RoostPaint", "*.rpaint.json")])
        if path:
            json.dump({"version": 1, "strokes": self.strokes}, open(path, "w"))
            messagebox.showinfo("Saved",
                f"Saved {len(self.strokes)} strokes.\n"
                f"Replay onto Roost with:\n  python3 replay.py {path}")

    def load(self):
        path = filedialog.askopenfilename(filetypes=[("RoostPaint", "*.rpaint.json")])
        if not path:
            return
        try:
            raw = json.load(open(path))
            loaded = [(s[0], s[1], [tuple(p) for p in s[2]])
                      for s in raw.get("strokes", [])]
            # Validate colors and modes
            for color, mode, pts in loaded:
                if color not in PALETTE:
                    raise ValueError(f"Unknown color: {color!r}")
                if mode not in ("thick", "thin"):
                    raise ValueError(f"Unknown mode: {mode!r}")
                if len(pts) < 1:
                    raise ValueError("Empty stroke")
            self.strokes = loaded
            self.undo_groups = [1] * len(loaded)  # each loaded stroke undoes independently
            self.redraw()
            self.update_status()
        except Exception as exc:
            messagebox.showerror("Load failed", str(exc))


# ---------------------------------------------------------------------------
# Entry point — GUI, headless export, or self-test
# ---------------------------------------------------------------------------

def _build_test_strokes():
    """Build a test drawing with a filled rect, filled ellipse, lines, and pencil marks."""
    strokes = []
    ds = SIZE

    def norm(x, y): return (round(x / ds, 4), round(y / ds, 4))
    def add(color, mode, pts): strokes.append((color, mode, pts))
    def add_xy(color, mode, xys): add(color, mode, [norm(x, y) for x, y in xys])

    # Background fill: filled blue rectangle (outline + scribble fill)
    add_xy("blue", "thick", [(50, 50), (280, 50), (280, 280), (50, 280), (50, 50)])
    spacing = THIN
    for line_pts in scribble_fill_rect(50, 50, 280, 280, spacing):
        add("blue", "thin", [norm(p[0], p[1]) for p in line_pts])

    # Filled red ellipse
    add_xy("red", "thick", ellipse_pts(310, 50, 480, 200))
    for line_pts in scribble_fill_ellipse(310, 50, 480, 200, spacing):
        add("red", "thin", [norm(p[0], p[1]) for p in line_pts])

    # Green lines (45° constrained)
    for i in range(5):
        y = 320 + i * 30
        cx1, cy1 = constrain_shape(50, y, 170, y + 50, "line")
        add_xy("green", "thick", [(50, y), (cx1, cy1)])

    # Yellow pencil scribble
    pts = [(200 + 80 * math.cos(t * 0.3), 380 + 60 * math.sin(t * 0.7))
           for t in range(60)]
    add_xy("yellow", "thick", pts)

    # Black outline ellipse (no fill)
    add_xy("black", "thick", ellipse_pts(300, 300, 480, 480))

    return strokes


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "--export":
        # python3 roostpaint.py --export drawing.rpaint.json [out.png]
        src = sys.argv[2]
        dst = sys.argv[3] if len(sys.argv) > 3 else src.replace(".rpaint.json", ".png")
        raw = json.load(open(src))["strokes"]
        strokes = [(s[0], s[1], [tuple(p) for p in s[2]]) for s in raw]
        render_strokes_to_png(strokes).save(dst)
        print(f"PNG saved: {dst} ({len(strokes)} strokes)")

    elif len(sys.argv) >= 2 and sys.argv[1] == "--selftest":
        out = sys.argv[2] if len(sys.argv) > 2 else "selftest.png"
        strokes = _build_test_strokes()
        img = render_strokes_to_png(strokes)
        img.save(out)
        print(f"selftest OK — {len(strokes)} strokes → {out}")

    else:
        import tkinter as tk
        from tkinter import filedialog, messagebox
        root = tk.Tk()
        RoostPaint(root)
        root.mainloop()
