"""How WIDE is each frame-to-frame change? The direct test of the clause.

  python docs/tube_span.py <frame_dir> <label>

For looks whose HUD furniture is driven from _Time (the shared chatter is),
no amount of parameter freezing gives a static control, so docs/tube_step.py
cannot isolate the tube on them. This measures the property the clause
actually names instead: a per-element fault changes a NARROW band of the
picture, a whole-scene one changes everything.

Run it on the same look with the tube off and on and compare the
distributions. The tube must not widen them.
"""
import sys, glob
import numpy as np
from PIL import Image

d, label = sys.argv[1], sys.argv[2]
f = sorted(glob.glob(d + "/frame_*.png"))
if len(f) < 2:
    raise SystemExit("need at least 2 frames in " + d)

load = lambda p: np.asarray(Image.open(p).convert("L"), dtype=np.int16)
spans, fracs = [], []
prev = load(f[0])
for p in f[1:]:
    cur = load(p)
    big = np.abs(cur - prev) > 32
    prev = cur
    if not big.any():
        spans.append(0.0); fracs.append(0.0); continue
    cols = np.where(big.any(axis=0))[0]
    spans.append(100.0 * len(cols) / big.shape[1])
    fracs.append(100.0 * big.mean())

spans = np.array(spans); fracs = np.array(fracs)
print("%-12s pairs %d  still %.0f%%" % (label, len(spans), 100.0 * (spans == 0).mean()))
print("   width changed: median %.2f%%  p90 %.2f%%  max %.2f%%"
      % (np.median(spans), np.percentile(spans, 90), spans.max()))
print("   pixels changed: median %.4f%%  max %.4f%%"
      % (np.median(fracs), fracs.max()))
print("   frame-wide pairs (>50%% of width): %d" % int((spans > 50).sum()))
