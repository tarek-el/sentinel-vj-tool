# Stroke width at native resolution, measured as FWHM with INTERPOLATED
# half-maximum crossings.
#
# The naive version counts samples above half-max, which over-reads by about
# one pixel: a stroke whose profile crosses half between samples still gets a
# whole sample counted at each end. Against a 2.5 px house minimum that error
# is 40 per cent, which is the difference between passing and failing - the
# first measurement of look 20 reported a 3.0 px minimum on that basis and so
# declared a pass it had not earned.
#
#   python measure_strokes.py <loupe capture> [all|warm|cool]
#
# warm isolates the amber annotation layer, cool the flow or subject layer,
# because they are drawn at different widths and the annotations are the ones
# that tend to be quietly thinned to push them back visually.
import sys, os
from PIL import Image
import numpy as np

path = sys.argv[1]
chan = sys.argv[2] if len(sys.argv) > 2 else "all"

a = np.asarray(Image.open(path).convert('RGB'), dtype=np.float64) / 255.0
lum = a @ np.array([0.2126, 0.7152, 0.0722])

if chan == "warm":
    m = (a[:, :, 0] > a[:, :, 2] * 1.25) & (a[:, :, 0] > 0.05)
    l = lum * m
elif chan == "cool":
    m = (a[:, :, 2] >= a[:, :, 0] * 0.95) & (a.max(2) > 0.03)
    l = lum * m
else:
    l = lum

H, W = l.shape
ws = []
for x in range(60, W - 60, 37):
    col = l[:, x]
    for i in range(2, H - 2):
        if col[i] > col[i - 1] and col[i] >= col[i + 1] and col[i] > 0.055:
            # PROMINENCE, not just height. fg_post adds shot noise that grows
            # with signal, so on a lit area its grain makes local maxima of a
            # few hundredths every couple of pixels; counted as strokes they
            # drag the measured minimum to 1.0 px and invent a failure. A peak
            # has to stand clear of its own flanks by a real margin before it
            # is treated as a drawn line.
            lo_i = i
            while lo_i > 1 and col[lo_i - 1] < col[lo_i]: lo_i -= 1
            hi_i = i
            while hi_i < H - 2 and col[hi_i + 1] < col[hi_i]: hi_i += 1
            if col[i] - max(col[lo_i], col[hi_i]) < 0.040: continue
            h = col[i] * 0.5
            j = i
            while j > 0 and col[j] > h:
                j -= 1
            k = i
            while k < H - 1 and col[k] > h:
                k += 1
            lo = j + (h - col[j]) / max(col[j + 1] - col[j], 1e-9)
            hi = k - (h - col[k]) / max(col[k - 1] - col[k], 1e-9)
            w = hi - lo
            if 0 < w < 40:
                ws.append(w)

name = os.path.basename(path)
ws = np.array(ws)
if len(ws) == 0:
    print("%-24s %-5s no strokes found" % (name, chan))
else:
    print("%-24s %-5s n=%-4d min %.2f  p05 %.2f  median %.2f  mean %.2f   under 2.5 px: %.1f%%"
          % (name, chan, len(ws), ws.min(), np.percentile(ws, 5),
             np.median(ws), ws.mean(), (ws < 2.5).mean() * 100))
