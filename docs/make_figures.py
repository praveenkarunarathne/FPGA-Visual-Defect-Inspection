"""make_figures.py - draws what the algorithm sees, straight from the golden model.
Writes docs/figs.json (PNG data URIs + numbers) used by the teaching page."""
import base64, io, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "python"))
from PIL import Image
from box_model import run, dilate, ideal_reference, T_MISS, T_EXTRA, G, N, REASONS, recip
from prep_image import read_mem

def uri(img):
    b = io.BytesIO(); img.save(b, "PNG"); return "data:image/png;base64," + base64.b64encode(b.getvalue()).decode()

def gray_img(g):
    im = Image.new("L", (N, N)); im.putdata(list(g)); return im

def edge_img(r):
    im = Image.new("RGB", (N, N), (12, 12, 12)); px = im.load()
    for i, e in enumerate(r["edge"]):
        if e: px[i % N, i // N] = (255, 255, 255)
    if r["found"]:
        for x in range(r["xmin"], r["xmax"] + 1):
            px[x, r["ymin"]] = px[x, r["ymax"]] = (255, 214, 0)
        for y in range(r["ymin"], r["ymax"] + 1):
            px[r["xmin"], y] = px[r["xmax"], y] = (255, 214, 0)
    return im

def grid_img(rows, bad=None, on=(255, 255, 255), off=(34, 34, 34), badc=(235, 40, 40), bg=None):
    im = Image.new("RGB", (G, G)); px = im.load()
    for y in range(G):
        for x in range(G):
            v = rows[y] >> x & 1
            c = off
            if bg is not None and bg[y] >> x & 1: c = (60, 90, 70)
            if v: c = on
            if v and bad is not None and bad[y] >> x & 1: c = badc
            px[x, y] = c
    return im

ref = ideal_reference()
rdil = dilate(ref, T_EXTRA)
out = {"cases": {}}
names = ["box_small", "box_large", "box_shifted", "missing_side", "circle", "box_with_x", "rectangle_wide", "box_rot15"]
for n in names:
    g = read_mem(os.path.join(HERE, "..", "sim", "images", n + ".mem"))
    r = run(g)
    tdil = dilate(r["test_rows"], T_MISS)
    miss_rows = [ref[y] & ~tdil[y] for y in range(G)]
    extra_rows = [r["test_rows"][y] & ~rdil[y] for y in range(G)]
    out["cases"][n] = dict(
        photo=uri(Image.open(os.path.join(HERE, "..", "sim", "images", n + ".jpg")).convert("L").resize((240, 240))),
        gray=uri(gray_img(g)), edge=uri(edge_img(r)),
        grid=uri(grid_img(r["test_rows"], bad=extra_rows, bg=rdil)),
        refcmp=uri(grid_img(ref, bad=miss_rows, on=(40, 200, 90), bg=tdil)),
        xmin=r["xmin"], xmax=r["xmax"], ymin=r["ymin"], ymax=r["ymax"], w=r["w"], h=r["h"],
        missing=r["missing"], extra=r["extra"], mean=r["mean"], thr=r["thr"], edges=r["edge_count"],
        passed=r["passed"], reason=REASONS[r["reason"]],
        rw=recip(r["w"]) if r["found"] else 0)
out["ref"] = uri(grid_img(ref, on=(40, 200, 90)))
out["rdil"] = uri(grid_img(rdil, on=(60, 90, 70)))
json.dump(out, open(os.path.join(HERE, "figs.json"), "w"))
for n in names:
    c = out["cases"][n]; print(n, c["xmin"], c["xmax"], c["w"], c["h"], c["missing"], c["extra"], c["reason"], c["rw"])
