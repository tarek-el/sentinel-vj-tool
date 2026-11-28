"""Re-run the metric over cached thumbnails, with no re-render.

  python docs/tl_reanalyse.py <dir-with-*_thumbs.npy> <fps>

Rewrites timelapse_results.jsonl from scratch.
"""
import sys, os, glob, json
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from timelapse import analyse

d, fps = sys.argv[1], float(sys.argv[2])
out = os.path.join(d, "timelapse_results.jsonl")
rows = []
for p in sorted(glob.glob(os.path.join(d, "*_thumbs.npy"))):
    label = os.path.basename(p)[:-len("_thumbs.npy")]
    F = np.load(p).astype(np.float32)
    rows.append(analyse(F, fps, label))
with open(out, "w", encoding="utf-8") as f:
    for r in rows:
        f.write(json.dumps(r) + "\n")
print(f"\nwrote {len(rows)} rows -> {out}")
