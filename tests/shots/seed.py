#!/usr/bin/env python3
"""Makes the home folder every screenshot run starts from: same names, sizes and dates each time.

  seed.py HOME
"""
import hashlib
import os
import shutil
import sys
import urllib.parse

from PIL import Image, ImageDraw
from PIL.PngImagePlugin import PngInfo

# 15 January 2026 12:00 UTC: long enough ago that the informal date format never says "today"
WHEN = 1768478400


def write(path, size=0, data=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data if data is not None else b"a line of text\n" * (size // 15 + 1) if size else b"")


def picture(path, colour, size=(640, 480)):
    image = Image.new("RGB", size, colour)
    draw = ImageDraw.Draw(image)
    draw.ellipse((size[0] // 4, size[1] // 4, size[0] * 3 // 4, size[1] * 3 // 4), fill=(250, 250, 250))
    image.save(path)


def thumbnail(home, path):
    """What a thumbnailer would have left in the cache, as none runs on the private bus"""
    uri = "file://" + urllib.parse.quote(path)
    name = hashlib.md5(uri.encode()).hexdigest() + ".png"
    info = PngInfo()
    info.add_text("Thumb::URI", uri)
    info.add_text("Thumb::MTime", str(WHEN))
    for folder, edge in (("normal", 128), ("large", 256), ("x-large", 512)):
        target = os.path.join(home, ".cache/thumbnails", folder, name)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        image = Image.open(path)
        image.thumbnail((edge, edge))
        image.save(target, pnginfo=info)


def main(home):
    shutil.rmtree(home, ignore_errors=True)
    os.makedirs(home)
    documents = home + "/Documents"
    for folder in ("Desktop", "Documents/Recipes", "Documents/Travel", "Documents/Work", "Documents/Empty",
                   "Downloads", "Music", "Pictures", "Public", "Templates", "Videos"):
        os.makedirs(os.path.join(home, folder), exist_ok=True)

    for name, size in (("Budget.csv", 2400), ("Itinerary.txt", 900), ("Letter.txt", 300), ("Meeting notes.txt", 5200),
                       ("Reading list.md", 640), ("A file with a much longer name that has to wrap onto two lines.txt", 40),
                       (".hidden-settings", 20), ("Read only.txt", 120), ("Recipes/Soup.txt", 80),
                       ("Travel/Packing list.txt", 200), ("Travel/Tickets/Train.txt", 60), ("Work/Report.md", 7000)):
        write(os.path.join(documents, name), size)
    os.chmod(documents + "/Read only.txt", 0o444)
    os.symlink("Letter.txt", documents + "/Link to Letter.txt")
    write(home + "/Templates/Text file.txt")

    pictures = []
    for name, colour in (("Harbour.png", (40, 110, 180)), ("Meadow.png", (80, 160, 90)), ("Sunset.png", (220, 120, 60))):
        path = home + "/Pictures/" + name
        picture(path, colour)
        pictures.append(path)

    for root, folders, files in os.walk(home, topdown=False):
        for name in folders + files:
            os.utime(os.path.join(root, name), (WHEN, WHEN), follow_symlinks=False)
    for path in pictures:
        thumbnail(home, path)


if __name__ == "__main__":
    main(os.path.abspath(sys.argv[1]))
