# Acceptance sweep: compare every built look's fg_post output against the
# client pack's own reference still, which already carries its lens chain.
import sys, os, json
from PIL import Image
import numpy as np

REF = sys.argv[1]
CAPS = sys.argv[2]

PAIRS = {
    "L01_frosted":  "01_frosted_bloom",
    "L02_reeded":   "02_reeded_glass",
    "L03_sort":     "03_pixel_sort",
    "L04_topo":     "04_topo_scan",
    "L05_caustics": "05_caustics",
    "L06_dust":     "06_dust_storm",
    "L07_slit":     "07_light_slit_fog",
    "L08_lines":    "08_drifting_lines",
    "L09_behind":   "09_light_behind_glass",
    "L10_eclipse":  "10_eclipse",
    "G12_water":    "12_black_water",
    "G20_flow":     "20_hud_flow_field",
}

def stats(path):
    im = Image.open(path).convert('RGB').resize((1920,147), Image.LANCZOS)
    a = np.asarray(im, dtype=np.float32)/255.0
    l = a @ np.array([0.2126,0.7152,0.0722], dtype=np.float32)
    sat = a.max(2) - a.min(2)
    rows = [float(l[i*147//6:(i+1)*147//6].mean()) for i in range(6)]
    return dict(mean=float(l.mean()), med=float(np.median(l)),
                p99=float(np.percentile(l,99)), lit=float((l>0.08).mean()),
                hot=float((l>0.25).mean()), blk=float((l<0.02).mean()),
                sat=float(sat.mean()), rows=rows)

def verdict(r, m):
    bad = []
    if m['mean'] > r['mean']*1.7 or m['mean'] < r['mean']*0.55: bad.append('level')
    if m['blk'] > r['blk']+0.18 or m['blk'] < r['blk']-0.18:    bad.append('black')
    if m['sat'] < r['sat']*0.55:                                bad.append('chroma')
    if m['hot'] > r['hot']*2.5 + 0.01:                          bad.append('highlights')
    rr = np.array(r['rows']); mm = np.array(m['rows'])
    rr = rr/max(rr.mean(),1e-6); mm = mm/max(mm.mean(),1e-6)
    if np.abs(rr-mm).mean() > 0.32:                             bad.append('distribution')
    return bad

print("%-14s %-7s %-7s %-7s %-7s %-7s %-7s  %s" % ("look","mean","med","p99","lit","black","chroma","flags"))
for node, ref in PAIRS.items():
    cap = os.path.join(CAPS, "sweep_%s.png" % node)
    rp  = os.path.join(REF, ref + ".png")
    if not os.path.exists(cap) or not os.path.exists(rp):
        print("%-14s  (missing capture)" % node); continue
    r = stats(rp); m = stats(cap)
    f = verdict(r, m)
    print("%-14s %.4f/%.4f %.4f/%.4f %.4f/%.4f %.3f/%.3f %.3f/%.3f %.4f/%.4f  %s"
          % (node, r['mean'],m['mean'], r['med'],m['med'], r['p99'],m['p99'],
             r['lit'],m['lit'], r['blk'],m['blk'], r['sat'],m['sat'],
             ",".join(f) if f else "ok"))
