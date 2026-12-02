"""build_page.py - fills template.html with the figures -> index.html"""
import json, os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "python"))
from box_model import run, REASONS
from prep_image import read_mem
from make_test_images import CASES
F = json.load(open(os.path.join(HERE, "figs.json")))
T = open(os.path.join(HERE, "template.html"), encoding="utf-8").read()

notes = {
 "box_small": ("Small box", "Box එක පළල pixels 41යි. Grid එකට ඇදුනම ලොකු box එක වගේමයි. Pen එක සාපේක්ෂව මහත නිසා ඇතුළේ දෙවෙනි edge ඉරක් පේනවා, ඒත් ඒක tolerance zone එක ඇතුළේ."),
 "box_large": ("Large box", "පළල 108. Small box එකට වඩා 2.6 ගුණයක් ලොකුයි. Grid එක එක වගේ. Missing 0, extra 0."),
 "box_shifted": ("Shifted box", "Box එක වම් පහළ කොනේ. Bounding box එක එතනටම යනවා, ඒ නිසා grid එක වෙනස් වෙන්නේ නැහැ."),
 "missing_side": ("Missing side", "දකුණු පැත්ත නැහැ. Top/bottom ඉරි දකුණට යන නිසා bounding box එක හරි. Reference එකේ දකුණු column එක රතු: missing 22 > 6."),
 "circle": ("Circle", "Reference box එකේ කොන් 4 ළඟ edges නැහැ. Missing 34 > 6."),
 "box_with_x": ("Box with X", "පැති ඔක්කොම තියෙනවා (missing 0). ඒත් ඇතුළේ X එක tolerance zone එකෙන් පිට: extra 147 > 24."),
 "rectangle_wide": ("Wide rectangle", "Normalize කළාම rectangle එකත් PASS. Square mode (SW2=1) දැම්මොත් dEF5."),
 "box_rot15": ("Box rotated 15°", "හැරුණු පැති bounding box දාරයට ගැලපෙන්නේ නැහැ. Missing 49. මේක අපේ design එකේ සීමාව."),
}
rows = []
for n, (title, txt) in notes.items():
    c = F["cases"][n]
    tag = '<span class="tag pass">PASS</span>' if c["passed"] else '<span class="tag fail">DEFECT · %s</span>' % c["reason"]
    rows.append('''<div class="case"><figure style="margin:0"><img class="px" alt="photo: %s" src="%s"><figcaption>photo</figcaption></figure>
<figure style="margin:0"><img class="px" alt="edge map" src="%s"><figcaption>Sobel + box</figcaption></figure>
<figure style="margin:0"><img class="px" alt="32x32 grid" src="%s"><figcaption>32×32 test</figcaption></figure>
<figure style="margin:0"><img class="px" alt="reference comparison" src="%s"><figcaption>reference check</figcaption></figure>
<div class="txt"><h3>%s %s</h3><p class="small" style="margin:0 0 6px">bbox x %d–%d, y %d–%d (w %d, h %d) · missing <b>%d</b> · extra <b>%d</b> · mean %d</p><p class="small" style="margin:0">%s</p></div></div>''' % (
        title, c["photo"], c["edge"], c["grid"], c["refcmp"], title, tag, c["xmin"], c["xmax"], c["ymin"], c["ymax"],
        c["w"], c["h"], c["missing"], c["extra"], c["mean"], txt))
T = T.replace("{{CASES}}", "\n".join(rows))
sim = []
for name, _, exp in CASES:
    r = run(read_mem(os.path.join(HERE, "..", "sim", "images", name + ".mem")))
    got = "PASS" if r["passed"] else "DEFECT (%s)" % REASONS[r["reason"]]
    cls = "pass" if r["passed"] else "fail"
    sim.append('<tr><td>%s</td><td>%s</td><td class="%s">%s</td><td class="n">%d</td><td class="n">%d</td></tr>' % (name, exp, cls, got, r["missing"], r["extra"]))
T = T.replace("{{SIMROWS}}", "\n".join(sim))
T = re.sub(r"\{\{(\w+)\.(\w+)\}\}", lambda m: F["cases"][m.group(1)][m.group(2)], T)
T = T.replace("{{ref}}", F["ref"]).replace("{{rdil}}", F["rdil"])
assert "{{" not in T, re.findall(r"\{\{[^}]*\}\}", T)[:5]
open(os.path.join(HERE, "index.html"), "w", encoding="utf-8").write(T)
print("ok", len(T))
