#!/usr/bin/env python3
"""Regenerate the landing page's favicons from the shipped app icon.

The site's tab icon IS the app icon, so there is one source of truth:
`ImpulseMirror/Assets.xcassets/AppIcon.appiconset`. Run this after changing it.

    python3 scripts/gen-favicons.py

Two crops, deliberately different:

* the tab icons are cropped tighter than the iOS icon. The app icon carries a
  wide margin because iOS masks it to a rounded rect; at 16px in a browser tab
  that margin shrinks the sphere to an unreadable dot.
* the apple-touch-icon keeps the icon's own margin, because iOS (again) masks
  it and adds no padding of its own.

Needs Pillow: `python3 -m pip install Pillow`.
"""

from pathlib import Path
import sys

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ICONSET = ROOT / "ImpulseMirror/Assets.xcassets/AppIcon.appiconset"
PUBLIC = ROOT / "site/public"

# The tab icons are the sphere alone on transparency, filling the frame. The
# app icon's cream backdrop is dropped: at 16px a browser tab shows the sphere
# against whatever the tab bar is, so the backdrop only shrank it.
TAB_MARGIN = 0.0

# Pixels trimmed off the mask radius (at full 1024 scale) so the sphere's own
# antialiased edge, which is blended against cream in the source, gets cut
# rather than left as a pale halo.
EDGE_TRIM = 2
TAB_SIZES = (32, 192)
TOUCH_SIZE = 180


def source_icon() -> Path:
    """The single 1024pt PNG in the appiconset (Contents.json names one)."""
    pngs = sorted(ICONSET.glob("*.png"))
    if len(pngs) != 1:
        sys.exit(f"expected exactly one PNG in {ICONSET}, found {len(pngs)}")
    return pngs[0]


def artwork_box(im: Image.Image) -> tuple[int, int, int, int]:
    """Bounding box of everything that is not the flat background colour.

    Measured rather than hardcoded so a redrawn icon re-crops correctly.
    """
    rgb = im.convert("RGB")
    flat = Image.new("RGB", rgb.size, rgb.getpixel((2, 2)))
    diff = ImageChops.difference(rgb, flat).convert("L").point(lambda v: v > 4 and 255)
    box = diff.getbbox()
    if box is None:
        sys.exit("app icon appears to be a single flat colour")
    return box


def main() -> None:
    src_path = source_icon()
    src = Image.open(src_path).convert("RGBA")

    left, top, right, bottom = artwork_box(src)
    side = max(right - left, bottom - top)
    side = round(side * (1 + 2 * TAB_MARGIN))
    cx, cy = (left + right) // 2, (top + bottom) // 2
    half = side // 2
    tight = src.crop((cx - half, cy - half, cx + half, cy + half))

    # Knock the cream out with a circular alpha mask, drawn at 4x and
    # downsampled so the edge stays smooth.
    ss = 4
    mask = Image.new("L", (tight.width * ss, tight.height * ss), 0)
    inset = EDGE_TRIM * ss
    ImageDraw.Draw(mask).ellipse(
        (inset, inset, mask.width - 1 - inset, mask.height - 1 - inset), fill=255
    )
    mask = mask.resize(tight.size, Image.LANCZOS)
    ball = tight.copy()
    ball.putalpha(mask)

    written = []
    for size in TAB_SIZES:
        out = PUBLIC / f"favicon-{size}.png"
        ball.resize((size, size), Image.LANCZOS).save(out, optimize=True)
        written.append(out)

    out = PUBLIC / "apple-touch-icon.png"
    src.resize((TOUCH_SIZE, TOUCH_SIZE), Image.LANCZOS).save(out, optimize=True)
    written.append(out)

    print(f"from {src_path.relative_to(ROOT)}:")
    for p in written:
        print(f"  {p.relative_to(ROOT)}  ({p.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
