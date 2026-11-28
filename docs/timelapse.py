"""Loop and liveliness analysis for a rendered PNG sequence.

Answers the three TIME criteria of the standing goal that a still cannot:

  * is it continuous, with no apparent looping?
  * is more than one thing happening?
  * does it hold for a minute without getting boring?

Usage:  python docs/timelapse.py <frame_dir> <fps> [label]

Method. Every frame is reduced to a small luminance thumbnail and compared
against EVERY OTHER FRAME, not just against frame 0. Comparing only to the
first frame misses a loop that never passes back through the opening state -
which is most of them, because a phase accumulator that wraps lands wherever
it lands.

  lag curve  L[k] = mean over i of distance(frame i, frame i+k)

A genuine repeat at period P puts a sharp minimum at k=P. The number that
matters is how deep that minimum is RELATIVE to the typical distance between
unrelated frames: a dip to 30% of baseline is a visible loop, a shallow ripple
is not.

A snap - the discontinuity when an accumulator wraps - is the opposite
signature: one adjacent pair far larger than its neighbours.
"""
import sys, os, glob
import numpy as np
from PIL import Image

TW, TH = 256, 20          # thumbnail; enough to localise motion, cheap to compare


def load(frame_dir):
    paths = sorted(glob.glob(os.path.join(frame_dir, "frame_*.png")))
    if not paths:
        raise SystemExit(f"no frame_*.png in {frame_dir}")
    out = np.empty((len(paths), TH, TW), dtype=np.float32)
    for i, p in enumerate(paths):
        im = Image.open(p).convert("L").resize((TW, TH), Image.BOX)
        out[i] = np.asarray(im, dtype=np.float32) / 255.0
    return out, paths


def analyse(F, fps, label):
    n = len(F)
    dur = n / fps

    # Global per-frame brightness is REMOVED before any distance is taken.
    # Several looks run Flicker at or near maximum, and fg_post adds grain; a
    # whole-frame brightness flutter otherwise dominates every distance and
    # flattens the lag curve, so a real loop hides behind the noise. Measured
    # on G18: adjacent-frame distance was 78% of the baseline distance between
    # unrelated frames, which is the signature of noise, not of motion.
    frame_mean = F.reshape(n, -1).mean(axis=1)
    flicker = float(frame_mean.std() / max(frame_mean.mean(), 1e-9))
    Fn = F - frame_mean[:, None, None]
    flat = Fn.reshape(n, -1)

    # Full pairwise distance. n is a few hundred, so the square matrix is cheap.
    D = np.abs(flat[:, None, :] - flat[None, :, :]).mean(axis=2)

    baseline = float(D[np.triu_indices(n, k=max(1, n // 4))].mean())

    # --- adjacent change: is it moving at all, and does it snap? ---
    adj = np.array([D[i, i + 1] for i in range(n - 1)])
    adj_med = float(np.median(adj))
    snap_i = int(np.argmax(adj))
    snap_ratio = float(adj[snap_i] / max(adj_med, 1e-9))

    # --- lag curve ---
    max_lag = n - 1
    lags, Lk = [], []
    for k in range(1, max_lag):
        d = np.array([D[i, i + k] for i in range(n - k)])
        if len(d) < 8:          # too few pairs to trust
            break
        lags.append(k)
        Lk.append(float(d.mean()))
    lags = np.array(lags); Lk = np.array(Lk)

    # A loop is a LOCAL MINIMUM in the lag curve - the picture drifts away and
    # then comes BACK. Taking the global minimum above some cutoff is wrong:
    # for a look that never repeats, the curve rises monotonically out of the
    # origin and the minimum always lands on the cutoff itself, which reports
    # a false loop at exactly the cutoff. (It did: L10 and L01 both came back
    # "LOOPS at 1.5s", which was the cutoff, not a period.)
    #
    # Lags beyond n/2 are also dropped: they average over too few pairs to be
    # stable, and a spurious dip out there is an artifact of the sample count.
    lo = max(2, int(1.5 * fps))
    hi = min(len(lags), n // 2)
    best_lag, best_val, loop_ratio = 0, 0.0, 1.0
    w = max(2, int(0.7 * fps))              # half-width of the local window
    for j in range(lo, hi):
        k, val = int(lags[j]), float(Lk[j])
        a, b = max(0, j - w), min(len(Lk), j + w + 1)
        if val > Lk[a:b].min() + 1e-12:
            continue                         # not a local minimum
        # how deep is the dip against the surrounding trend?
        shoulder = max(float(np.median(np.concatenate([Lk[a:j], Lk[j + 1:b]]))), 1e-9)
        ratio = val / shoulder
        if ratio < 0.97 and (best_lag == 0 or ratio < loop_ratio):
            best_lag, best_val, loop_ratio = k, val, ratio
    if best_lag == 0:                        # no dip anywhere: monotone drift
        best_lag, best_val, loop_ratio = 0, float(Lk[hi - 1]), 1.0

    # --- liveliness: how much NEW state appears over the run ---
    # distance from each frame to the nearest EARLIER frame outside a short
    # window. High = constantly producing states it has not been in before.
    nov = []
    w = max(1, int(1.0 * fps))
    for i in range(w + 1, n):
        nov.append(float(D[i, : i - w].min()))
    novelty = float(np.mean(nov)) if nov else 0.0

    # --- does the LARGE-SCALE COMPOSITION move, or only the texture? ---
    # This is the "busy but going nowhere" test, and it is the one that catches
    # the way a look gets boring over a minute. G18 with Flight at 0 churns its
    # surface detail every frame - adjacent distance is high, novelty is high,
    # no repeat is found - while the big dark plain sits in exactly the same
    # part of the wall for the whole minute. Fine detail changing is not the
    # composition changing, and only the second one stops a wall being dull.
    #
    # Block-average hard (256x20 -> 32x4), drop each frame's mean again, and
    # ask the same novelty question of what is left.
    CW, CH = 32, 4
    C = Fn.reshape(n, CH, TH // CH, CW, TW // CW).mean(axis=(2, 4))
    cflat = C.reshape(n, -1)
    CD = np.abs(cflat[:, None, :] - cflat[None, :, :]).mean(axis=2)
    c_base = float(CD[np.triu_indices(n, k=max(1, n // 4))].mean())
    cnov = [float(CD[i, : i - w].min()) for i in range(w + 1, n)] if n > w + 1 else [0.0]
    c_novelty = float(np.mean(cnov))
    # 1.0 = the layout wanders as freely as unrelated frames differ;
    # near 0 = the layout is pinned and only texture is moving.
    layout_churn = c_novelty / max(c_base, 1e-9)

    # --- spatial coverage: is any of this 26 m wall simply empty? ---
    # Time-averaged luminance per column. A column that is dark in EVERY frame
    # is a hole in the composition, and on a 13:1 wall a hole is a quarter of
    # the room. Variance alone cannot see this: grain and flicker give even a
    # black column variance, which is how an earlier version of this script
    # scored a wall with a visibly dead quarter at "83% active".
    coltime = F.mean(axis=0).mean(axis=0)              # length TW, 0..1
    ref = float(np.percentile(coltime, 90))
    dead_cols = float((coltime < 0.08 * max(ref, 1e-9)).mean())

    # motion, measured on the flicker-removed frames
    colvar = Fn.var(axis=0).mean(axis=0)
    cv = colvar / max(colvar.max(), 1e-9)
    active_cols = float((cv > 0.15).mean())

    # longest contiguous dead run, as a fraction of the width
    best = run = 0
    for c in coltime:
        run = run + 1 if c < 0.08 * max(ref, 1e-9) else 0
        best = max(best, run)
    dead_run = best / TW

    # --- verdicts ---
    v = []
    if adj_med < 0.0015:
        v.append("STATIC: adjacent frames barely differ")
    if best_lag and loop_ratio < 0.70:
        v.append(f"LOOPS at {best_lag/fps:.1f}s (dip to {loop_ratio*100:.0f}% of local trend)")
    elif best_lag and loop_ratio < 0.90:
        v.append(f"partial repeat near {best_lag/fps:.1f}s ({loop_ratio*100:.0f}%)")
    if snap_ratio > 6.0:
        v.append(f"SNAP at t={snap_i/fps:.1f}s ({snap_ratio:.1f}x median step)")
    if novelty < 0.004:
        v.append("LOW NOVELTY: revisits earlier states")
    if active_cols < 0.35:
        v.append(f"motion confined to {active_cols*100:.0f}% of the width")
    if layout_churn < 0.30 and adj_med >= 0.0015:
        v.append(f"TEXTURE ONLY: layout churn {layout_churn:.2f} - detail moves, "
                 f"composition does not")
    if dead_run > 0.12:
        v.append(f"DEAD BAND: {dead_run*100:.0f}% of the width unlit in every frame")
    elif dead_cols > 0.20:
        v.append(f"{dead_cols*100:.0f}% of columns unlit in every frame")
    if not v:
        v.append("continuous, no repeat found, motion spread across the wall")

    print(f"\n=== {label}  ({n} frames, {dur:.0f}s @ {fps}fps) ===")
    print(f"  adjacent step   median {adj_med:.5f}   max {adj.max():.5f} "
          f"({snap_ratio:.1f}x) at t={snap_i/fps:.1f}s")
    print(f"  baseline dist   {baseline:.5f}    flicker {flicker*100:.1f}%")
    rep = f"lag {best_lag/fps:5.1f}s   -> {loop_ratio*100:5.1f}% of local trend" \
          if best_lag else "none found (lag curve rises monotonically)"
    print(f"  best repeat     {rep}")
    print(f"  novelty         {novelty:.5f}   layout churn {layout_churn:.2f}")
    print(f"  active width    {active_cols*100:.0f}%   dead {dead_cols*100:.0f}% "
          f"(longest run {dead_run*100:.0f}%)")
    for s in v:
        print(f"  * {s}")
    return dict(label=label, n=n, dur=dur, adj_med=adj_med, snap_ratio=snap_ratio,
                snap_t=snap_i / fps, baseline=baseline, loop_lag=best_lag / fps,
                loop_ratio=loop_ratio, novelty=novelty, active_cols=active_cols,
                dead_cols=dead_cols, dead_run=dead_run, flicker=flicker,
                layout_churn=layout_churn,
                verdicts=v)


if __name__ == "__main__":
    d = sys.argv[1]
    fps = float(sys.argv[2])
    label = sys.argv[3] if len(sys.argv) > 3 else os.path.basename(d.rstrip("/\\"))
    F, paths = load(d)
    r = analyse(F, fps, label)
    import json
    print("\nJSON " + json.dumps(r))
