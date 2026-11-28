"""Per-element proof for the analogue clause.

  python docs/tube_step.py <frame_dir>

The test that works, after two that did not. G25 has a persistent state
buffer and keeps cooking live between a reload and a render, so TWO renders
are never at the same animation phase - diffing them measures the roll, not
the tube. Instead one render steps `tube` from 0 to its value at the halfway
frame with `speed_mul` tracked to 0 throughout, so the geometry is frozen and
identical in every frame and the only thing that changes is the tube.

Prints the control first: if the tube-off half is not bit-identical frame to
frame, the test is void and nothing below it means anything.
"""
import sys, glob
import numpy as np
from PIL import Image

d = sys.argv[1]
f = sorted(glob.glob(d + "/frame_*.png"))
if not f:
    raise SystemExit("no frames in " + d)
half = len(f) // 2
load = lambda p: np.asarray(Image.open(p).convert("L"), dtype=np.int16)

base = load(f[0])
drift = max(int(np.abs(load(f[i]) - base).max()) for i in range(1, half))
print("CONTROL  tube-off frames 0..%d max drift from frame 0: %d %s"
      % (half - 1, drift, "(frozen, test valid)" if drift == 0 else "(NOT FROZEN - TEST VOID)"))
if drift != 0:
    raise SystemExit(1)

quiet = 0
events = []
for i in range(half, len(f)):
    dd = np.abs(load(f[i]) - base)
    big = dd > 32
    if not big.any():
        quiet += 1
        continue
    cols = np.where(big.any(axis=0))[0]
    rows = np.where(big.any(axis=1))[0]
    events.append((i, big.mean() * 100, 100.0 * len(cols) / dd.shape[1],
                   cols.min(), cols.max(), rows.min(), rows.max(), int(dd.max())))

n = len(f) - half
print("tube-on frames: %d   quiet: %d (%.0f%%)   with events: %d"
      % (n, quiet, 100.0 * quiet / n, len(events)))
for e in events:
    print("  f%02d  %.4f%% of pixels  %.2f%% of width  cols %d..%d  rows %d..%d  max %d" % e)
if events:
    print("widest event: %.2f%% of width   largest: %.4f%% of pixels"
          % (max(e[2] for e in events), max(e[1] for e in events)))
