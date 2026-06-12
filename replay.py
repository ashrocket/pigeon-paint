#!/usr/bin/env python3
"""Replay a RoostPaint .rpaint.json file onto the real Roost scratchpad.

The Roost pen is speed-sensitive: fast cursor movement paints thick,
slow movement paints thin. This script reproduces that by pacing the
synthetic mouse moves.

Setup (macOS):
  pip3 install pyautogui
  System Settings > Privacy & Security > Accessibility: allow your terminal.

Usage:
  1. Open the Roost macOS app and open the Scratchpad (message + > Scratchpad).
  2. Run:  python3 replay.py mydrawing.rpaint.json
  3. When prompted, hover the mouse over the TOP-LEFT corner of the white
     canvas and press Enter; then the BOTTOM-RIGHT corner and press Enter;
     then hover each color swatch when prompted.
  4. Hands off the mouse while it draws.
"""
import json
import sys
import time

try:
    import pyautogui
except ImportError:
    sys.exit("pip3 install pyautogui first")

pyautogui.PAUSE = 0  # we pace manually

COLORS = ["black", "white", "red", "blue", "green", "yellow"]


def ask_point(label):
    input(f"Hover the mouse over {label} and press Enter... ")
    p = pyautogui.position()
    print(f"  {label}: {p.x},{p.y}")
    return p.x, p.y


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: replay.py drawing.rpaint.json")
    strokes = json.load(open(sys.argv[1]))["strokes"]

    x0, y0 = ask_point("the TOP-LEFT corner of the canvas")
    x1, y1 = ask_point("the BOTTOM-RIGHT corner of the canvas")
    swatches = {c: ask_point(f"the {c.upper()} swatch") for c in COLORS}

    print(f"Replaying {len(strokes)} strokes in 3 seconds — hands off the mouse!")
    time.sleep(3)

    last_color = None
    for color, mode, pts in strokes:
        if color != last_color:
            pyautogui.click(*swatches[color])
            time.sleep(0.15)
            last_color = color
        px = [(x0 + u * (x1 - x0), y0 + v * (y1 - y0)) for u, v in pts]
        pyautogui.moveTo(*px[0])
        pyautogui.mouseDown()
        time.sleep(0.05)
        step_pause = 0.04 if mode == "thin" else 0.0  # slow = thin, fast = thick
        for x, y in px[1:]:
            pyautogui.moveTo(x, y)
            if step_pause:
                time.sleep(step_pause)
        pyautogui.mouseUp()
        time.sleep(0.1)
    print("Done. Review the scratchpad, then tap Done in Roost.")


if __name__ == "__main__":
    main()
