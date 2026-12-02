"""
make_test_images.py - create fake "phone photos" of hand-drawn shapes.

They are NOT a replacement for real photos. They let us test the Verilog in
simulation and see the algorithm's limits before lab time.
Each photo: 1200x1200 paper with uneven lighting + noise + JPEG, wobbly pen lines.

Output (in ../sim/images/):  <name>.jpg, <name>.mem (128x128 bytes for $readmemh)
"""
import math, os, random, sys
from PIL import Image, ImageDraw, ImageFilter
sys.path.insert(0, os.path.dirname(__file__))
from prep_image import load_gray128, to_bytes, write_mem

S = 1200


def paper(seed):
    rnd = random.Random(seed)
    img = Image.new("L", (S, S))
    px = img.load()
    a, b = rnd.uniform(-0.03, 0.03), rnd.uniform(-0.03, 0.03)
    base = rnd.randint(180, 215)
    for y in range(0, S, 4):
        for x in range(0, S, 4):
            v = int(base + a * (x - S / 2) + b * (y - S / 2))
            for yy in range(y, y + 4):
                for xx in range(x, x + 4):
                    px[xx, yy] = max(0, min(255, v))
    return img


def wobbly(p0, p1, rnd, amp, steps=24):
    """points along a line with smooth random sideways wobble (hand drawing)."""
    (x0, y0), (x1, y1) = p0, p1
    L = math.hypot(x1 - x0, y1 - y0) or 1
    nx, ny = -(y1 - y0) / L, (x1 - x0) / L
    ph1, ph2 = rnd.uniform(0, 6.3), rnd.uniform(0, 6.3)
    pts = []
    for i in range(steps + 1):
        t = i / steps
        off = amp * (0.6 * math.sin(2 * math.pi * t + ph1) + 0.4 * math.sin(5 * math.pi * t + ph2))
        pts.append((x0 + (x1 - x0) * t + nx * off, y0 + (y1 - y0) * t + ny * off))
    return pts


def draw_poly(d, corners, rnd, width, amp, skip=(), closed=True, gap=0.0):
    n = len(corners)
    for i in range(n if closed else n - 1):
        if i in skip:
            continue
        p0, p1 = corners[i], corners[(i + 1) % n]
        if gap and i == 0:                        # leave a small gap at the start of side 0
            p0 = (p0[0] + (p1[0] - p0[0]) * gap, p0[1] + (p1[1] - p0[1]) * gap)
        d.line(wobbly(p0, p1, rnd, amp), fill=40, width=width, joint="curve")


def rect(cx, cy, w, h, angle=0.0):
    c, s = math.cos(math.radians(angle)), math.sin(math.radians(angle))
    pts = []
    for dx, dy in [(-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2)]:
        pts.append((cx + dx * c - dy * s, cy + dx * s + dy * c))
    return pts


def make(name, kind, seed, outdir):
    rnd = random.Random(seed)
    img = paper(seed)
    d = ImageDraw.Draw(img)
    W = 22  # pen width in photo pixels (~2 mm marker if paper fills the photo)
    amp = 10
    if kind == "box_small":
        draw_poly(d, rect(600, 600, 330, 300), rnd, W, amp * 0.6)
    elif kind == "box_large":
        draw_poly(d, rect(600, 600, 950, 900), rnd, W, amp)
    elif kind == "box_shifted":
        draw_poly(d, rect(380, 820, 480, 440), rnd, W, amp)
    elif kind == "square":
        draw_poly(d, rect(600, 600, 640, 640), rnd, W, amp)
    elif kind == "rectangle_wide":
        draw_poly(d, rect(600, 600, 900, 420), rnd, W, amp)
    elif kind == "box_rot5":
        draw_poly(d, rect(600, 600, 640, 600, 5), rnd, W, amp)
    elif kind == "box_rot15":
        draw_poly(d, rect(600, 600, 640, 600, 15), rnd, W, amp)
    elif kind == "box_small_gap":
        draw_poly(d, rect(600, 600, 640, 600), rnd, W, amp, gap=0.08)
    elif kind == "missing_side":
        draw_poly(d, rect(600, 600, 640, 600), rnd, W, amp, skip=(1,))
    elif kind == "half_side":
        draw_poly(d, rect(600, 600, 640, 600), rnd, W, amp, gap=0.5)
    elif kind == "circle":
        pts = [(600 + 320 * math.cos(t / 40 * 2 * math.pi) + rnd.uniform(-4, 4),
                600 + 310 * math.sin(t / 40 * 2 * math.pi) + rnd.uniform(-4, 4)) for t in range(41)]
        d.line(pts, fill=40, width=W, joint="curve")
    elif kind == "triangle":
        draw_poly(d, [(600, 280), (920, 880), (280, 880)], rnd, W, amp)
    elif kind == "box_with_x":
        c = rect(600, 600, 640, 600)
        draw_poly(d, c, rnd, W, amp)
        d.line(wobbly(c[0], c[2], rnd, amp), fill=40, width=W)
        d.line(wobbly(c[1], c[3], rnd, amp), fill=40, width=W)
    elif kind == "blank":
        pass
    img = img.filter(ImageFilter.GaussianBlur(1.5))
    noise = Image.effect_noise((S, S), 12)
    img = Image.blend(img, noise, 0.06)
    jpg = os.path.join(outdir, name + ".jpg")
    img.save(jpg, quality=85)
    g = to_bytes(load_gray128(jpg))
    write_mem(g, os.path.join(outdir, name + ".mem"))
    return jpg


CASES = [  # name, kind, expected result for a "box" reference
    ("box_small", "box_small", "PASS"),
    ("box_large", "box_large", "PASS"),
    ("box_shifted", "box_shifted", "PASS"),
    ("square", "square", "PASS"),
    ("rectangle_wide", "rectangle_wide", "PASS"),
    ("box_rot5", "box_rot5", "PASS"),
    ("box_small_gap", "box_small_gap", "PASS"),
    ("box_rot15", "box_rot15", "DEFECT"),
    ("missing_side", "missing_side", "DEFECT"),
    ("half_side", "half_side", "DEFECT"),
    ("circle", "circle", "DEFECT"),
    ("triangle", "triangle", "DEFECT"),
    ("box_with_x", "box_with_x", "DEFECT"),
    ("blank", "blank", "DEFECT"),
]

if __name__ == "__main__":
    out = os.path.join(os.path.dirname(__file__), "..", "sim", "images")
    os.makedirs(out, exist_ok=True)
    for i, (name, kind, _) in enumerate(CASES):
        make(name, kind, 100 + i, out)
        print("made", name)
