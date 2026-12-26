"""check.py DIR: how far the texels of DIR/run/FRAMES.BIN are from their place, for every ninth picture.
A pixel is right if its colour is that of a texel within 1 (2) of the place that perspective gives, computed exactly for
the triangle that owns it in the exact model of the DSP's spans.  Target artefact: no DOS counterpart.  build.py calls it."""
import pickle, sys
from multiprocessing import Pool
import numpy as np
import uwfilm as U

keep = {}


def one(a):
    d, n = a
    if d not in keep: keep[d] = pickle.load(open(d + "/scene.pkl", "rb"))
    s = keep[d]; F = np.fromfile(d + "/run/FRAMES.BIN", ">u2").reshape(-1, U.H, U.W)[n]
    f = dict(s.frames[n]); s.use(f["set"]); k, line, left, right, far = s.spans(f); v = s.view(f); level = f["level"]
    own = -np.ones((U.H, U.W), int); depth = s.bucket(far)
    for i in np.lexsort((-k, -depth[k])): own[line[i], left[i]:right[i]] = k[i]
    off, pixels = np.zeros(4, int), 0           # perspective: over 1, over 2; without: over 1, over 2
    for t in np.unique(own[own >= 0]):
        ys, xs = np.nonzero(own == t); p = v[list(s.tri[t])]
        X, Y = p[:, 0] / p[:, 2] * 400 + 128, p[:, 1] / p[:, 2] * 1000 + U.H / 2
        try: w = np.linalg.solve(np.array([X, Y, [1, 1, 1]]), np.array([xs + .5, ys + .5, np.ones(len(xs))]))
        except np.linalg.LinAlgError: continue
        clut, page = s.table[t]; colours = np.asarray(s.cluts[clut + level[t]]); page = np.frombuffer(s.pages[page], np.uint8).reshape(256, 256)
        uv, q = np.array(s.uv[t]).T, w / p[:, 2:3]; pixels += len(xs)
        for m, place in enumerate(((uv @ q) / q.sum(0), uv @ w)):
            place = np.floor(place + .5).astype(int)
            for R in 1, 2:
                ok = np.zeros(len(xs), bool)
                for du in range(-R, R + 1):
                    for dv in range(-R, R + 1): ok |= colours[page[np.clip(place[1] + dv, 0, 255), np.clip(place[0] + du, 0, 255)]] == F[ys, xs]
                off[2 * m + R - 1] += (~ok).sum()
    return pixels, off


if __name__ == "__main__":
    N = [(sys.argv[1], n) for n in range(2, U.PICS, 9)]
    with Pool(8) as p: r = p.map(one, N, 2)
    px = sum(x[0] for x in r); off = sum(x[1] for x in r) / px * 100
    print("%d pictures, %d pixels: %.1f %% over 1 texel from the perspective place, %.1f %% over 2; from the affine one %.1f %%, %.1f %%" % (len(r), px, *off))
