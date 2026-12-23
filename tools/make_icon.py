#!/usr/bin/env python3
"""Generates FRAME's app icon: deep navy rounded square, bold orange
film-frame corner marks, white play triangle. High contrast, not faded.
Run: python3 tools/make_icon.py  (needs Pillow)"""
import json
from pathlib import Path
from PIL import Image, ImageDraw

S = 2048
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
# FRAME icon: evolution of original blueprint-grid placeholder.
# Thick white rounded border, inner deep midnight-blue/navy/teal gradient,
# thin white geometric construction lines (quarter grid, diagonals,
# two concentric circles). No camera/film symbols, no text.
d0 = ImageDraw.Draw(img)
# Outer white border (subtle dimensional finish: light gray edge)
d0.rounded_rectangle([70, 70, S - 70, S - 70], radius=470,
                     fill=(252, 253, 255, 255), outline=(205, 214, 228, 255), width=10)
# Inner gradient: brighter blue-teal upper/center -> dark navy lower
inner = 215
iw = S - 2 * inner
grad = Image.new("RGB", (iw, iw))
px = grad.load()
top = (72, 156, 196)      # brighter blue-teal, softer
mid = (34, 96, 152)        # deep blue, softened to match theme
bot = (16, 48, 96)         # navy, not near-black
for y in range(iw):
    t = y / iw
    if t < 0.5:
        a, b, u = top, mid, t * 2
    else:
        a, b, u = mid, bot, (t - 0.5) * 2
    row = tuple(int(a[i] + (b[i] - a[i]) * u) for i in range(3))
    for x in range(iw):
        # subtle radial brightening toward upper-center
        dx = (x - iw * 0.42) / iw
        dy = (y - iw * 0.30) / iw
        glow = max(0.0, 1.0 - (dx * dx + dy * dy) * 3.2) * 34
        px[x, y] = tuple(min(255, int(row[i] + glow)) for i in range(3))
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([inner, inner, S - inner, S - inner], radius=330, fill=255)
img.paste(grad, (inner, inner), mask.crop((inner, inner, S - inner, S - inner)))
d = ImageDraw.Draw(img)
line = (255, 255, 255, 235)
w = 20
span = S - 2 * inner
for i in (1, 2, 3):
    x = inner + span * i // 4
    d.line([(x, inner), (x, S - inner)], fill=line, width=w)
    d.line([(inner, x), (S - inner, x)], fill=line, width=w)
d.line([(inner, inner), (S - inner, S - inner)], fill=line, width=w)
d.line([(S - inner, inner), (inner, S - inner)], fill=line, width=w)
for r in (560, 390):
    d.ellipse([S // 2 - r, S // 2 - r, S // 2 + r, S // 2 + r], outline=line, width=w)
# Re-clip lines to inner rounded square, keep white border
clip = Image.new("RGBA", (S, S), (0, 0, 0, 0))
base = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(base).rounded_rectangle([70, 70, S - 70, S - 70], radius=470,
                                       fill=(252, 253, 255, 255), outline=(205, 214, 228, 255), width=10)
inner_img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
inner_img.paste(img, (0, 0), mask)
base.alpha_composite(inner_img)
img = base

out = Path(__file__).resolve().parent.parent / "FRAME/Assets.xcassets/AppIcon.appiconset"
out.mkdir(parents=True, exist_ok=True)
entries = []
for points, scale in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1),
                      (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]:
    px = points * scale
    name = f"icon_{points}x{points}@{scale}x.png"
    img.resize((px, px), Image.LANCZOS).save(out / name)
    entries.append({"idiom": "mac", "size": f"{points}x{points}",
                    "scale": f"{scale}x", "filename": name})
(out / "Contents.json").write_text(json.dumps(
    {"images": entries, "info": {"author": "xcode", "version": 1}}, indent=2))
(out.parent / "Contents.json").write_text(json.dumps(
    {"info": {"author": "xcode", "version": 1}}, indent=2))
print("icon written to", out)
