"""run_all_sims.py - Icarus Verilog regression: every test image, compared with the
Python golden model.  Usage (from the sim folder):  python run_all_sims.py"""
import os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "python"))
from box_model import run, reply_bytes, REASONS
from prep_image import read_mem
from make_test_images import CASES

os.chdir(HERE)
os.makedirs("expected", exist_ok=True)
rtl = [os.path.join("..", "rtl", f) for f in sorted(os.listdir("../rtl")) if f.endswith(".v") and f != "uart_echo_top.v"]
subprocess.check_call(["iverilog", "-g2005", "-o", "tb.vvp", "tb_top.v"] + rtl)

def write_exp(r, path):
    with open(path, "w") as f:
        for v in reply_bytes(r, 1):
            f.write("%02x\n" % v)

runs = [(name, exp, None, 0) for name, _, exp in CASES]
runs += [("square", "PASS", None, 4), ("rectangle_wide", "DEFECT", None, 4)]   # SW[2]=1 square mode
runs += [("box_small", "PASS", "box_large", 0)]                                 # real photo as reference
ok = 0
for name, expect, refname, sw in runs:
    g = read_mem("images/%s.mem" % name)
    args = ["vvp", "-n", "tb.vvp", "+IMG=images/%s.mem" % name, "+SW=%d" % sw]
    ref_rows = None
    if refname:
        rr = run(read_mem("images/%s.mem" % refname), thr_mode=sw & 3, is_ref=True)
        write_exp(rr, "expected/%s_asref.exp" % refname)
        ref_rows = rr["new_ref"]
        args += ["+REF=images/%s.mem" % refname, "+EXPREF=expected/%s_asref.exp" % refname]
    r = run(g, ref_rows=ref_rows, thr_mode=sw & 3, square_mode=bool(sw & 4))
    write_exp(r, "expected/%s.exp" % name)
    args.append("+EXP=expected/%s.exp" % name)
    out = subprocess.run(args, capture_output=True, text=True).stdout
    match = "RESULT: OK" in out
    got = "PASS" if r["passed"] else "DEFECT"
    good = match and got == expect
    ok += good
    tag = name + (" (SW=%d)" % sw if sw else "") + (" ref=" + refname if refname else "")
    print("%-34s model=%-6s %-20s expected=%-6s  RTL==model: %s  %s" %
          (tag, got, REASONS[r["reason"]], expect, "yes" if match else "NO", "OK" if good else "<-- CHECK"))
    if not match:
        print(out)
print("\n%d / %d runs OK" % (ok, len(runs)))
sys.exit(0 if ok == len(runs) else 1)
