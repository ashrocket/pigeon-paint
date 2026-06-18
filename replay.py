#!/usr/bin/env python3
"""Replay a RoostPaint .rpaint.json file onto the real Roost scratchpad.

Usage:
  replay                          # pick from list, optional preview
  replay reflecting_pool_v9       # run by name (no path/extension needed)
  replay reflecting_pool_v9.rpaint.json
  replay /full/path/to/file.rpaint.json
"""
import glob
import json
import os
import subprocess
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SIM_DIR    = os.path.normpath(os.path.join(SCRIPT_DIR, "..", "roost_sim"))

try:
    import pyautogui
except ImportError:
    sys.exit("pip install pyautogui")

try:
    from pynput import keyboard as kb
except ImportError:
    sys.exit("pip install pynput")

pyautogui.PAUSE = 0

COLORS = ["black", "white", "red", "blue", "green", "yellow"]


# ── file discovery ────────────────────────────────────────────────────────────

def find_rpaint_files():
    return sorted(glob.glob(os.path.join(SCRIPT_DIR, "*.rpaint.json")))


def resolve_path(arg):
    if os.path.exists(arg):
        return arg
    stem = arg.replace(".rpaint.json", "")
    candidate = os.path.join(SCRIPT_DIR, f"{stem}.rpaint.json")
    if os.path.exists(candidate):
        return candidate
    sys.exit(f"Not found: {arg}")


def find_preview(stem):
    hits = []
    for d in [SIM_DIR, SCRIPT_DIR]:
        hits += glob.glob(os.path.join(d, f"{stem}*.png"))
    bigs = [h for h in hits if "_big" in h]
    return (bigs or hits or [None])[0]


# ── preview ───────────────────────────────────────────────────────────────────

def show_preview(png):
    if not png:
        return
    imgcat = subprocess.run(["which", "imgcat"], capture_output=True, text=True).stdout.strip()
    if imgcat:
        subprocess.run([imgcat, png])
    else:
        print(f"  opening in Preview.app…")
        subprocess.Popen(["open", "-a", "Preview", png])


# ── interactive pick ──────────────────────────────────────────────────────────

def pick_file():
    files = find_rpaint_files()
    if not files:
        sys.exit("No .rpaint.json files found in " + SCRIPT_DIR)

    print("\nAvailable drawings:\n")
    for i, f in enumerate(files, 1):
        stem = os.path.basename(f).replace(".rpaint.json", "")
        note = "  [preview]" if find_preview(stem) else ""
        print(f"  {i}.  {stem}{note}")
    print()

    raw = input("Pick a number (Enter to cancel): ").strip()
    if not raw:
        sys.exit(0)
    idx = int(raw) - 1
    if not (0 <= idx < len(files)):
        sys.exit("Invalid choice")

    chosen = files[idx]
    stem   = os.path.basename(chosen).replace(".rpaint.json", "")
    png    = find_preview(stem)

    if png:
        ans = input("Preview before replaying? [Y/n] ").strip().lower()
        if ans != "n":
            show_preview(png)
            input("Press Enter when ready to calibrate… ")

    return chosen


# ── calibration (global Return key — no terminal-click needed) ────────────────

def wait_for_enter(prompt):
    print(prompt, end="", flush=True)
    done = []

    def on_press(key):
        if key in (kb.Key.enter, kb.Key.return_):
            done.append(True)
            return False

    with kb.Listener(on_press=on_press) as listener:
        listener.join()
    print()


def ask_point(label):
    wait_for_enter(f"Hover over {label} and press RETURN… ")
    p = pyautogui.position()
    print(f"  ✓  ({p.x}, {p.y})")
    return p.x, p.y


# ── replay ────────────────────────────────────────────────────────────────────

def main():
    if len(sys.argv) == 1:
        rpaint_path = pick_file()
    else:
        rpaint_path = resolve_path(sys.argv[1])

    strokes = json.load(open(rpaint_path))["strokes"]
    print(f"\n{os.path.basename(rpaint_path)}  ({len(strokes)} strokes)\n")

    print("=== Calibration — RETURN works globally, no need to re-focus ===\n")
    x0, y0 = ask_point("TOP-LEFT corner of canvas")
    x1, y1 = ask_point("BOTTOM-RIGHT corner of canvas")
    swatches = {c: ask_point(f"{c.upper()} swatch") for c in COLORS}

    print("\nHands off the mouse — drawing in:")
    for i in range(3, 0, -1):
        print(f"  {i}…"); time.sleep(1)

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
        for x, y in px[1:]:
            pyautogui.moveTo(x, y)
            if mode == "thin":
                time.sleep(0.04)
        pyautogui.mouseUp()
        time.sleep(0.1)

    print("Done. Tap Done in Roost to attach the scratchpad.")


if __name__ == "__main__":
    main()
