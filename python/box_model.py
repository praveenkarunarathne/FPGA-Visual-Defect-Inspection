"""
box_model.py  -  Bit-exact Python "golden model" of the FPGA design.

Project: FPGA-Based Visual Defect Inspection Using Sobel Edge Detection
         and Reference-Image Comparison  (size/position tolerant version)

The FPGA (rtl/box_inspector.v) does exactly the same integer steps as the
functions below.  We use this file to:
  1. try the algorithm on real phone photos without the board,
  2. create the expected answers for the Verilog testbench,
  3. check that the board's reply over UART matches (send_image.py).

Image: 128 x 128, 8-bit grayscale, address = y*128 + x.
"""

N = 128            # image width = height
G = 32             # normalized grid size (G x G)
MARGIN = 4         # ignore pixels closer than this to the image border
MIN_PROJ = 4       # a row/column needs >= this many edge pixels to count for the bounding box
MIN_SIZE = 24      # bounding box must be at least this many pixels wide and high
T_MISS = 2         # tolerance (cells) when checking that every reference cell is present
T_EXTRA = 5        # tolerance (cells) when checking that no extra lines exist (covers pen thickness)
MISS_LIMIT = 6     # more missing cells than this  -> DEFECT (missing / broken side)
EXTRA_LIMIT = 24   # more extra cells than this    -> DEFECT (wrong shape / extra lines)

REASONS = {0: "PASS", 1: "NO OBJECT", 2: "TOO SMALL", 3: "MISSING PART",
           4: "EXTRA / WRONG SHAPE", 5: "NOT SQUARE"}

MASK32 = (1 << G) - 1


def sobel_threshold(mean, thr_mode):
    """SW[2:1] choose how sensitive the Sobel edge test is."""
    if thr_mode == 0:
        return mean                       # default
    if thr_mode == 1:
        return mean >> 1                  # more sensitive (faint pencil)
    if thr_mode == 2:
        return mean + (mean >> 1)         # less sensitive (noisy paper)
    return mean >> 2                      # very sensitive


def ideal_reference():
    """Default reference image: a perfect box outline in the 32x32 grid."""
    rows = []
    for y in range(G):
        if y == 0 or y == G - 1:
            rows.append(MASK32)
        else:
            rows.append(1 | (1 << (G - 1)))
    return rows


def dilate(rows, rad):
    """Grow every 1-cell by 'rad' cells in x and y (a square neighbourhood)."""
    def hdil(r):
        out = r
        for d in range(1, 7):
            if d <= rad:
                out |= ((r << d) & MASK32) | (r >> d)
        return out
    out = []
    for y in range(G):
        acc = 0
        for dy in range(-6, 7):
            yy = y + dy
            if abs(dy) <= rad and 0 <= yy < G:
                acc |= hdil(rows[yy])
        out.append(acc)
    return out


def popcount(v):
    return bin(v).count("1")


def recip(d):
    """floor(2^21 / d) - the FPGA computes this with a 22-step divider."""
    return (1 << 21) // d


def sobel_edges(gray, thr):
    """Return list of 0/1 edge pixels (len N*N). Border margin is always 0."""
    edge = [0] * (N * N)
    for y in range(N):
        for x in range(N):
            if MARGIN <= x < N - MARGIN and MARGIN <= y < N - MARGIN:
                p = lambda dx, dy: gray[(y + dy) * N + (x + dx)]
                gx = (p(1, -1) + 2 * p(1, 0) + p(1, 1)) - (p(-1, -1) + 2 * p(-1, 0) + p(-1, 1))
                gy = (p(-1, 1) + 2 * p(0, 1) + p(1, 1)) - (p(-1, -1) + 2 * p(0, -1) + p(1, -1))
                mag = abs(gx) + abs(gy)
                edge[y * N + x] = 1 if mag > thr else 0
    return edge


def normalize(edge, xmin, xmax, ymin, ymax):
    """Scale the inside of the bounding box onto a G x G grid (OR pooling)."""
    w = xmax - xmin + 1
    h = ymax - ymin + 1
    rw, rh = recip(w), recip(h)
    rows = [0] * G
    for y in range(ymin, ymax + 1):
        gy = ((y - ymin) * rh) >> 16
        for x in range(xmin, xmax + 1):
            if edge[y * N + x]:
                gx = ((x - xmin) * rw) >> 16
                rows[gy] |= 1 << gx
    return rows


def run(gray, ref_rows=None, thr_mode=0, square_mode=False, is_ref=False):
    """Run the whole FPGA algorithm on one 128x128 image.
    gray: list/bytes of 16384 values 0..255."""
    assert len(gray) == N * N
    if ref_rows is None:
        ref_rows = ideal_reference()
    mean = sum(gray) >> 14
    thr = sobel_threshold(mean, thr_mode)
    edge = sobel_edges(gray, thr)
    edge_count = sum(edge)

    # --- bounding box from row / column projections ---
    rows_ok = [y for y in range(N) if sum(edge[y * N:(y + 1) * N]) >= MIN_PROJ]
    cols_ok = [x for x in range(N) if sum(edge[y * N + x] for y in range(N)) >= MIN_PROJ]
    found = bool(rows_ok) and bool(cols_ok)
    xmin = cols_ok[0] if found else 0
    xmax = cols_ok[-1] if found else 0
    ymin = rows_ok[0] if found else 0
    ymax = rows_ok[-1] if found else 0
    w = xmax - xmin + 1
    h = ymax - ymin + 1
    size_ok = found and w >= MIN_SIZE and h >= MIN_SIZE

    test_rows = [0] * G
    if size_ok:
        test_rows = normalize(edge, xmin, xmax, ymin, ymax)

    new_ref = None
    missing = extra = 0
    if size_ok and is_ref:
        new_ref = test_rows[:]
    elif size_ok:
        tdil = dilate(test_rows, T_MISS)
        rdil = dilate(ref_rows, T_EXTRA)
        missing = sum(popcount(ref_rows[y] & ~tdil[y] & MASK32) for y in range(G))
        extra = sum(popcount(test_rows[y] & ~rdil[y] & MASK32) for y in range(G))

    aspect_ok = (7 * w <= 8 * h) and (7 * h <= 8 * w)
    miss_ok = missing <= MISS_LIMIT
    extra_ok = extra <= EXTRA_LIMIT
    if not found:
        reason = 1
    elif not size_ok:
        reason = 2
    elif is_ref:
        reason = 0
    elif not miss_ok:
        reason = 3
    elif not extra_ok:
        reason = 4
    elif square_mode and not aspect_ok:
        reason = 5
    else:
        reason = 0
    passed = reason == 0
    cells = sum(popcount(r) for r in test_rows)

    return dict(mean=mean, thr=thr, edge=edge, edge_count=edge_count, found=found,
                xmin=xmin, xmax=xmax, ymin=ymin, ymax=ymax, w=w, h=h,
                size_ok=size_ok, test_rows=test_rows, ref_rows=ref_rows,
                new_ref=new_ref, missing=missing, extra=extra, cells=cells,
                miss_ok=miss_ok, extra_ok=extra_ok, aspect_ok=aspect_ok,
                square_mode=square_mode, is_ref=is_ref, reason=reason,
                passed=passed)


def reply_bytes(r, img_count=0):
    """The 20-byte report the FPGA sends back over UART (see README)."""
    status = (int(r["passed"]) | int(r["found"]) << 1 | int(r["size_ok"]) << 2 |
              int(r["miss_ok"]) << 3 | int(r["extra_ok"]) << 4 |
              int(r["aspect_ok"]) << 5 | int(r["square_mode"]) << 6 |
              int(r["is_ref"]) << 7)
    b = [0xB5, status, r["mean"], (r["thr"] >> 8) & 3, r["thr"] & 0xFF,
         r["xmin"], r["xmax"], r["ymin"], r["ymax"],
         r["missing"] >> 8, r["missing"] & 0xFF, r["extra"] >> 8, r["extra"] & 0xFF,
         r["cells"] >> 8, r["cells"] & 0xFF,
         r["edge_count"] >> 8, r["edge_count"] & 0xFF,
         img_count & 0xFF, r["reason"]]
    chk = 0
    for v in b[1:]:
        chk ^= v
    b.append(chk)
    return bytes(b)


def parse_reply(b):
    if len(b) != 20 or b[0] != 0xB5:
        raise ValueError("bad reply header/length: %r" % (b,))
    chk = 0
    for v in b[1:19]:
        chk ^= v
    if chk != b[19]:
        raise ValueError("checksum error")
    s = b[1]
    return dict(passed=bool(s & 1), found=bool(s & 2), size_ok=bool(s & 4),
                miss_ok=bool(s & 8), extra_ok=bool(s & 16), aspect_ok=bool(s & 32),
                square_mode=bool(s & 64), is_ref=bool(s & 128),
                mean=b[2], thr=(b[3] << 8) | b[4], xmin=b[5], xmax=b[6],
                ymin=b[7], ymax=b[8], missing=(b[9] << 8) | b[10],
                extra=(b[11] << 8) | b[12], cells=(b[13] << 8) | b[14],
                edge_count=(b[15] << 8) | b[16], img_count=b[17], reason=b[18])


def grid_text(rows, other=None):
    """ASCII picture of a 32x32 grid ('#' = edge cell)."""
    lines = []
    for y in range(G):
        lines.append("".join("#" if rows[y] >> x & 1 else "." for x in range(G)))
    return "\n".join(lines)
