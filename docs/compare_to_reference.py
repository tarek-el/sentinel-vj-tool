import sys
from PIL import Image
import numpy as np

def stats(path, label):
    im = Image.open(path).convert('RGB')
    if im.size != (1920, 147):
        im = im.resize((1920, 147), Image.LANCZOS)
    a = np.asarray(im, dtype=np.float32)/255.0
    l = a @ np.array([0.2126,0.7152,0.0722], dtype=np.float32)
    sat = a.max(2) - a.min(2)
    print("%-14s mean %.4f  median %.4f  p99 %.4f  lit>0.08 %.3f  lit>0.25 %.3f  black<0.02 %.3f  sat %.4f"
          % (label, l.mean(), np.median(l), np.percentile(l,99), (l>0.08).mean(),
             (l>0.25).mean(), (l<0.02).mean(), sat.mean()))
    # row profile in 6 bands, top to bottom
    rows = [l[i*147//6:(i+1)*147//6].mean() for i in range(6)]
    print("                 rows " + " ".join("%.3f"%r for r in rows))

for p,lab in zip(sys.argv[1::2], sys.argv[2::2]):
    stats(p, lab)
