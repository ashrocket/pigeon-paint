# Pigeon Paint — MS Paint-style control for the Roost scratchpad

The Roost scratchpad gives you one speed-sensitive pen and six colors —
charming, but hard to draw with on a trackpad. Pigeon Paint gives you real
tools (pencil, straight lines, rectangles, ellipses, eraser, undo, the exact
Roost palette) and then **replays your drawing onto the real scratchpad**
with precise synthetic mouse strokes.

No AI, no generative art. Every stroke is yours — this is plumbing, not a
paintbrush that paints for you.

> The secret to drawing well on the scratchpad is using the **macOS** Roost
> app instead of the iOS app — a mouse beats a thumb.

Source: **https://github.com/ashrocket/pigeon-paint**

## Quick start (macOS)

```bash
python3 roostpaint.py          # draw with proper tools, File > Save
pip3 install pyautogui         # one-time, for the replayer
python3 replay.py art.rpaint.json
```

`replay.py` will ask you to hover the canvas corners and the six color
swatches once, then it drives the mouse for you. Allow your terminal under
*System Settings → Privacy & Security → Accessibility* first.

## How the pen behaves

- **Fast** cursor movement paints **thick** (~7px); **slow** paints **thin** (~3px).
  Pigeon Paint's thick/thin toggle maps to replay pacing automatically.
- Strokes are normalized 0–1 coordinates, so the same file replays correctly
  at any scratchpad window size.

## Publish your art

Send your finished scratchpad by bird to **@ashrocket** with a message
(#hashtags become tags) and the publish bot will post it to
[roostsocial.art](https://roostsocial.ashleyraiteri.workers.dev), then fly a
bird back to you with your login link.

## License

MIT. Files: `roostpaint.py` (editor), `replay.py` (scratchpad driver).
