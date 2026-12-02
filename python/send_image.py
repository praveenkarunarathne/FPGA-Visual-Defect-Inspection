"""
send_image.py - send phone photos to the FPGA and print the FPGA's decision.

  pip install pyserial pillow
  python send_image.py --port COM5 photo.jpg               (test image)
  python send_image.py --port COM5 --ref good_box.jpg       (store a new reference)
  python send_image.py --port COM5 --sw 4 photo.jpg         (tell the model SW[2]=1 square mode)
  python send_image.py --model-only photo.jpg               (no board: golden model only)
  python send_image.py --port COM5 --csv results.csv photos/*.jpg   (batch, log to CSV)

The laptop only: rotates, converts to gray, crops to a square, resizes to 128x128,
and sends 16384 bytes.  The FPGA does Sobel, box finding, normalization,
reference comparison and the PASS/DEFECT decision, then sends a 20-byte report.
The script also runs the Python golden model and says whether the board agrees.
--sw must match the board's switches SW[2:0] for the comparison to be meaningful.
"""
import argparse, csv, glob, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from prep_image import load_gray128, to_bytes, write_mem
from box_model import run, parse_reply, REASONS, grid_text, ideal_reference

FIELDS = ["passed", "reason", "xmin", "xmax", "ymin", "ymax", "missing", "extra",
          "cells", "edge_count", "mean", "thr"]


def send(ser, data, is_ref):
    ser.reset_input_buffer()
    ser.write(bytes([0xA5, 0x5A, 0x52 if is_ref else 0x54]) + data)
    ser.flush()
    reply = ser.read(20)                       # timeout set when port opened
    if len(reply) < 20:
        raise RuntimeError("no / short reply from FPGA (%d bytes). Check COM port, "
                           "bitstream, baud rate." % len(reply))
    return parse_reply(reply)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("images", nargs="+")
    ap.add_argument("--port")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--ref", action="store_true", help="send as reference image")
    ap.add_argument("--sw", type=int, default=0, help="board switches SW[2:0] (for the model)")
    ap.add_argument("--model-only", action="store_true")
    ap.add_argument("--save-preview", action="store_true", help="save the 128x128 gray image + .mem")
    ap.add_argument("--show-grid", action="store_true")
    ap.add_argument("--csv")
    a = ap.parse_args()

    ser = None
    if not a.model_only:
        import serial
        ser = serial.Serial(a.port, a.baud, timeout=5)
        time.sleep(0.2)
    ref_rows = ideal_reference()   # model's copy of the board's reference (resets with board)
    rows = []
    paths = [p for pat in a.images for p in (glob.glob(pat) or [pat])]
    for path in paths:
        img = load_gray128(path)
        data = to_bytes(img)
        if a.save_preview:
            base = os.path.splitext(path)[0]
            img.save(base + "_128.png")
            write_mem(data, base + "_128.mem")
        m = run(data, ref_rows=ref_rows, thr_mode=a.sw & 3, square_mode=bool(a.sw & 4), is_ref=a.ref)
        if a.ref and m["new_ref"]:
            ref_rows = m["new_ref"]
        line = {"file": os.path.basename(path), "model": "PASS" if m["passed"] else "DEFECT",
                "model_reason": REASONS[m["reason"]]}
        print("\n=== %s %s" % (path, "(REFERENCE)" if a.ref else ""))
        print("  model : %-6s %-20s bbox x=%d..%d y=%d..%d (w=%d h=%d) missing=%d extra=%d" % (
            line["model"], line["model_reason"], m["xmin"], m["xmax"], m["ymin"], m["ymax"],
            m["w"], m["h"], m["missing"], m["extra"]))
        if ser:
            t0 = time.time()
            f = send(ser, data, a.ref)
            dt = time.time() - t0
            agree = all(int(f[k]) == int(m[k]) for k in FIELDS)
            line.update(fpga="PASS" if f["passed"] else "DEFECT", fpga_reason=REASONS.get(f["reason"], "?"),
                        agree=agree, seconds=round(dt, 2))
            print("  FPGA  : %-6s %-20s bbox x=%d..%d y=%d..%d missing=%d extra=%d  (#%d, %.2f s)" % (
                line["fpga"], line["fpga_reason"], f["xmin"], f["xmax"], f["ymin"], f["ymax"],
                f["missing"], f["extra"], f["img_count"], dt))
            print("  board == model:", "YES" if agree else "NO  <-- see troubleshooting")
            if not agree:
                for k in FIELDS:
                    if int(f[k]) != int(m[k]):
                        print("     %s: FPGA=%s model=%s" % (k, f[k], m[k]))
        for k in ("w", "h", "missing", "extra", "mean"):
            line[k] = m[k]
        rows.append(line)
        if a.show_grid:
            print(grid_text(m["test_rows"]))
    if a.csv:
        keys = sorted({k for r in rows for k in r})
        with open(a.csv, "w", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=keys)
            w.writeheader(); w.writerows(rows)
        print("\nsaved", a.csv)


if __name__ == "__main__":
    main()
