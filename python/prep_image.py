"""
prep_image.py - phone photo -> 128x128 grayscale bytes (the ONLY job of the laptop
besides sending). No shape decision happens here.

Steps: fix phone rotation (EXIF) -> grayscale -> centre-crop to a square ->
resize to 128x128 with area averaging (this also removes small noise).
"""
from PIL import Image, ImageOps

N = 128


def load_gray128(path, crop=None):
    img = Image.open(path)
    img = ImageOps.exif_transpose(img)        # phone photos store rotation in EXIF
    img = img.convert("L")                     # 8-bit grayscale
    if crop:                                   # optional manual crop "x,y,w,h" in photo pixels
        x, y, w, h = crop
        img = img.crop((x, y, x + w, y + h))
    w, h = img.size
    s = min(w, h)
    img = img.crop(((w - s) // 2, (h - s) // 2, (w - s) // 2 + s, (h - s) // 2 + s))
    img = img.resize((N, N), Image.BOX)        # area average downscale
    return img


def to_bytes(img):
    return bytes(img.getdata())


def write_mem(data, path):
    """$readmemh file: one hex byte per line (used by the Verilog testbench)."""
    with open(path, "w") as f:
        for v in data:
            f.write("%02x\n" % v)


def read_mem(path):
    with open(path) as f:
        return bytes(int(l, 16) for l in f if l.strip())
