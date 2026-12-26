#!/usr/bin/env python3
"""Compares two shoot.py folders.

  compare.py BEFORE AFTER OUT

Writes OUT/<state>.png (before, after, and the differing pixels in red on a faded copy) for each state that differs,
and OUT/report.md with the differing pixel count and bounding box of every state.
"""
import os
import sys

from PIL import Image, ImageChops, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import states

IGNORE = {s["name"]: states.IGNORE + s.get("ignore", []) for s in states.STATES}


def main(before, after, out):
    os.makedirs(out, exist_ok=True)
    rows = []
    for name in sorted(set(os.listdir(before)) | set(os.listdir(after))):
        if not name.endswith(".png"):
            continue
        a_path, b_path = os.path.join(before, name), os.path.join(after, name)
        state = name[:-4]
        if not os.path.exists(a_path) or not os.path.exists(b_path):
            rows.append((state, "missing " + ("before" if not os.path.exists(a_path) else "after"), ""))
            continue
        a, b = Image.open(a_path).convert("RGB"), Image.open(b_path).convert("RGB")
        if a.size != b.size:
            rows.append((state, "size %s and %s" % (a.size, b.size), ""))
            continue
        red, green, blue = ImageChops.difference(a, b).split()
        mask = ImageChops.lighter(ImageChops.lighter(red, green), blue).point(lambda v: 255 if v else 0)
        draw = ImageDraw.Draw(mask)
        for box in IGNORE.get(state, states.IGNORE):
            draw.rectangle(box, fill=0)
        count = mask.histogram()[255]
        if not count:
            rows.append((state, "0", ""))
            if os.path.exists(os.path.join(out, name)):
                os.remove(os.path.join(out, name))
            continue
        box = mask.getbbox()
        rows.append((state, str(count), "%d,%d to %d,%d" % box))
        marked = Image.blend(b, Image.new("RGB", b.size, "white"), 0.6)
        marked.paste((230, 0, 40), mask=mask)
        sheet = Image.new("RGB", (a.width * 3 + 16, a.height), (255, 0, 255))
        for i, image in enumerate((a, b, marked)):
            sheet.paste(image, (i * (a.width + 8), 0))
        sheet.save(os.path.join(out, name))
    with open(os.path.join(out, "report.md"), "w") as f:
        f.write("| State | Differing pixels | Area |\n|---|---|---|\n")
        for row in rows:
            f.write("| %s | %s | %s |\n" % row)
    print("%d of %d states identical" % (sum(1 for r in rows if r[1] == "0"), len(rows)))


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
