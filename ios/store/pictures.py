#!/usr/bin/env python3
"""Makes screenshots/ from the iOS workflow's artifacts (gh run download <run> -D <folder>):
    pictures.py <folder>
Turns the iPad's wide pictures upright and removes the alpha channel, which Apple refuses."""
import pathlib, sys
from PIL import Image

SIZES = {"iphone": ("iphone69-", (1320, 2868)), "ipad": ("ipad13-", (2752, 2064))}
# On an iPad the sky and the path fit in the first picture.
SKIP = {("ipad", "store-03-eclipse-path.png")}
out = pathlib.Path(__file__).resolve().parent / "screenshots"
found = {d: sorted(pathlib.Path(sys.argv[1]).glob(f"**/{d}/store-*.png")) for d in SIZES}
if not all(found.values()):
    sys.exit("no store pictures for both devices there")
for old in out.glob("*.png"):
    old.unlink()
for device, (prefix, size) in SIZES.items():
    for file in found[device]:
        if (device, file.name) in SKIP:
            continue
        picture = Image.open(file).convert("RGB")
        if picture.size == size[::-1]:
            picture = picture.rotate(90, expand=True)
        if picture.size != size:
            sys.exit(f"{file.name} is {picture.size}, not {size}")
        picture.save(out / (prefix + file.name.removeprefix("store-")), optimize=True)
