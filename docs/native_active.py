"""Active-width at NATIVE resolution, as a cross-check on the thumbnail metric.

  python docs/native_active.py <frame_dir> <label>

docs/timelapse.py measures per-column motion on a 256x20 thumbnail, which is a
22x box average of a 5616x432 frame. That average is fine for a look whose
light is spread, and it destroys a look drawn as thin bright highlights on
black - it already produced a wrong STATIC verdict once in this project
(see the correction at the head of docs/TIME-AUDIT.md). This measures the same
quantity with no averaging at all, on full-resolution columns.
"""
import sys, glob, os
import numpy as np
from PIL import Image

frame_dir, label = sys.argv[1], sys.argv[2]
paths = sorted(glob.glob(os.path.join(frame_dir, "frame_*.png")))
if not paths:
    raise SystemExit("no frames in " + frame_dir)

cols = None
prev = None
acc = None
for i, fp in enumerate(paths):
    a = np.asarray(Image.open(fp).convert("L"), dtype=np.float32) / 255.0
    # Per-column mean luminance at FULL width: one value per native column.
    c = a.mean(axis=0)
    c -= c.mean()                       # remove whole-frame brightness
    if prev is not None:
        d = np.abs(c - prev)
        acc = d if acc is None else acc + d
    prev = c

acc /= max(len(paths) - 1, 1)
# A column counts as active if it moves at all above a floor set by the
# quietest tenth of the frame, which is the noise floor of the render itself.
floor = np.percentile(acc, 10) * 3.0 + 1e-7
active = (acc > floor).mean()
print("%s  native columns %d  active %.1f%%  floor %.2e  median %.2e  max %.2e"
      % (label, len(acc), active * 100.0, floor, np.median(acc), acc.max()))
# Where is the motion?
seg = acc.reshape(16, -1).mean(axis=1)
print("  per-sixteenth:", " ".join("%.0e" % v for v in seg))
