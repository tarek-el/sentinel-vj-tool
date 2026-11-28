"""Per-look step of the time-lapse sweep: analyse, keep a filmstrip, free the disk.

  python docs/tl_process.py <frame_dir> <fps> <label> <strip_out_dir>

Writes <label>_strip.png (6 frames down the run, stacked) and appends one JSON
line to <strip_out_dir>/timelapse_results.jsonl, then DELETES the PNG sequence,
which is ~1.7 GB per look.
"""
import sys, os, glob, json, shutil
import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from timelapse import load, analyse

frame_dir, fps, label, out_dir = sys.argv[1], float(sys.argv[2]), sys.argv[3], sys.argv[4]
os.makedirs(out_dir, exist_ok=True)

paths = sorted(glob.glob(os.path.join(frame_dir, "frame_*.png")))
if not paths:
    raise SystemExit(f"no frames in {frame_dir}")

F, _ = load(frame_dir)

# Cache the thumbnails (a few MB) BEFORE deleting the 600 MB of PNGs, so that
# improving the metric later costs a re-analysis and not a re-render. The first
# pass of this sweep had to re-render four looks because the lag-curve test was
# wrong and the frames were already gone.
np.save(os.path.join(out_dir, f"{label}_thumbs.npy"), F.astype(np.float16))

r = analyse(F, fps, label)

# Filmstrip: 6 moments across the run, each squeezed to a readable width.
idx = [int(round(i * (len(paths) - 1) / 5)) for i in range(6)]
SW = 1400
tiles = []
for i in idx:
    im = Image.open(paths[i]).convert("RGB")
    h = max(1, round(im.height * SW / im.width))
    tiles.append((i, im.resize((SW, h), Image.LANCZOS)))
th = tiles[0][1].height
strip = Image.new("RGB", (SW, (th + 4) * len(tiles)), (20, 20, 20))
for k, (i, t) in enumerate(tiles):
    strip.paste(t, (0, k * (th + 4)))
strip_path = os.path.join(out_dir, f"{label}_strip.png")
strip.save(strip_path)
r["strip"] = strip_path
r["strip_times"] = [round(i / fps, 1) for i in idx]

with open(os.path.join(out_dir, "timelapse_results.jsonl"), "a", encoding="utf-8") as f:
    f.write(json.dumps(r) + "\n")

shutil.rmtree(frame_dir, ignore_errors=True)
print(f"  strip -> {strip_path}")
print(f"  frames deleted: {frame_dir}")
