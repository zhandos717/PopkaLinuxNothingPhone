#!/usr/bin/env python3
"""RAW burst -> JPEG: align, robust merge, white balance, tone. numpy + Pillow only (runs on the phone)."""
import argparse, glob, json, os, shutil, time
import numpy as np
from PIL import Image

BLACK, WHITE = 64, 1023


def load_raw(path, w, h, stride):
    # SRGGB10_CSI2P: 4 pixels in 5 bytes, the 5th byte holds the 2 low bits of each
    b = np.fromfile(path, np.uint8)[: h * stride].reshape(h, stride)[:, : w * 5 // 4].reshape(h, w // 4, 5)
    hi = b[..., :4].astype(np.uint16) << 2
    lo = b[..., 4:5]
    hi |= (lo >> np.array([0, 2, 4, 6], np.uint8)) & 3
    return hi.reshape(h, w)


def planes(m):
    p = np.stack([m[0::2, 0::2], m[0::2, 1::2], m[1::2, 0::2], m[1::2, 1::2]]).astype(np.float32)
    return np.clip((p - BLACK) / (WHITE - BLACK), 0, None)


def down(img, f):
    h, w = img.shape[0] // f * f, img.shape[1] // f * f
    return img[:h, :w].reshape(h // f, f, w // f, f).mean((1, 3))


def tile_cost(ref, img, ts, base, oy, ox, l1):
    """Cost of every ts x ts tile of ref against img sampled at pixel + base(tile) + (oy, ox)."""
    h, w = ref.shape
    th, tw = h // ts, w // ts
    yy = np.arange(th * ts); xx = np.arange(tw * ts)
    by = np.kron(base[..., 0], np.ones((ts, ts), np.int32))
    bx = np.kron(base[..., 1], np.ones((ts, ts), np.int32))
    sy = np.clip(yy[:, None] + by + oy, 0, h - 1)
    sx = np.clip(xx[None, :] + bx + ox, 0, w - 1)
    d = ref[: th * ts, : tw * ts] - img[sy, sx]
    d = np.abs(d) if l1 else d * d
    return d.reshape(th, ts, tw, ts).sum((1, 3))


def align(ref, img):
    """Coarse-to-fine tile alignment (HDR+ style). Returns per-tile (dy, dx) in gray pixels, tile 16."""
    factors = [1, 2, 4, 4]                       # gray -> /2 -> /8 -> /32
    pr, pi = [ref], [img]
    for f in factors[1:]:
        pr.append(down(pr[-1], f)); pi.append(down(pi[-1], f))
    tiles = [16, 16, 16, 8]
    radius = [1, 4, 4, 4]
    flow = None
    for lvl in range(len(pr) - 1, -1, -1):
        r, i, ts = pr[lvl], pi[lvl], tiles[lvl]
        th, tw = r.shape[0] // ts, r.shape[1] // ts
        if flow is None:
            base = np.zeros((th, tw, 2), np.int32)
        else:
            up = flow * factors[lvl + 1]
            cov = tiles[lvl + 1] * factors[lvl + 1] // ts
            base = np.repeat(np.repeat(up, cov, 0), cov, 1)
            base = np.pad(base, ((0, max(0, th - base.shape[0])), (0, max(0, tw - base.shape[1])), (0, 0)),
                          mode="edge")[:th, :tw]
        best = np.full((th, tw), np.inf, np.float32)
        flow = base.copy()
        rad = radius[lvl]
        for oy in range(-rad, rad + 1):
            for ox in range(-rad, rad + 1):
                c = tile_cost(r, i, ts, base, oy, ox, l1=(lvl == 0))
                c = c * (1 + 0.002 * (abs(oy) + abs(ox)))       # prefer small moves on flat tiles
                better = c < best
                best[better] = c[better]
                flow[better] = base[better] + (oy, ox)
    return flow, tiles[0]


def warp(p, flow, ts):
    """Shift each ts x ts tile of every plane by its integer flow (flow is in plane pixels)."""
    c, h, w = p.shape
    yy, xx = np.mgrid[0:h, 0:w]
    ty = np.minimum(yy // ts, flow.shape[0] - 1)
    tx = np.minimum(xx // ts, flow.shape[1] - 1)
    sy = np.clip(yy + flow[ty, tx, 0], 0, h - 1)
    sx = np.clip(xx + flow[ty, tx, 1], 0, w - 1)
    return p[:, sy, sx]


def box(img, r):
    k = 2 * r + 1
    s = np.cumsum(np.cumsum(np.pad(img, ((r + 1, r), (r + 1, r)), mode="edge"), 0), 1)
    return (s[k:, k:] - s[:-k, k:] - s[k:, :-k] + s[:-k, :-k]) / (k * k)


def merge(frames, ref_idx, log):
    ref = frames[ref_idx]
    gray_ref = ref.mean(0)
    # noise: sigma^2 ~ a*x + b, estimated from the reference via local differences
    d = (gray_ref[1:, :] - gray_ref[:-1, :]) / np.sqrt(2)
    lvl = box(gray_ref, 2)[1:, :]
    bins = np.clip((lvl * 20).astype(int), 0, 19)
    var = np.array([np.median(np.abs(d[bins == k])) ** 2 * 2.2 if (bins == k).sum() > 500 else np.nan for k in range(20)])
    xs = (np.arange(20) + 0.5) / 20
    ok = ~np.isnan(var)
    a, b = np.polyfit(xs[ok], var[ok], 1) if ok.sum() > 2 else (1e-4, 1e-5)
    a, b = max(a, 1e-6), max(b, 1e-7)
    log["noise"] = [float(a), float(b)]

    acc = ref.copy()
    wsum = np.ones_like(gray_ref)
    sig2 = a * box(gray_ref, 2) + b
    for k, f in enumerate(frames):
        if k == ref_idx:
            continue
        flow, ts = align(gray_ref, f.mean(0))
        al = warp(f, flow, ts)
        diff = box(al.mean(0) - gray_ref, 2)
        # robust weight: matching areas average in, mismatches (motion, misalignment) fall back to the reference
        wgt = np.exp(-diff * diff / (sig2 / 25 * 4 + 1e-12))
        wgt[wgt < 0.05] = 0
        acc += al * wgt
        wsum += wgt
    log["merged_weight_mean"] = float(wsum.mean())
    return acc / wsum


def white_balance(rgb, log):
    flat = rgb.reshape(-1, 3)
    lum = flat.mean(1)
    sel = (lum > np.percentile(lum, 5)) & (flat.max(1) < 0.95)
    px = flat[sel]
    g = px.mean(0); g = g[1] / g
    for _ in range(4):                       # grey world restricted to near-neutral pixels
        q = px * g
        ch = q / (q.mean(1, keepdims=True) + 1e-6)
        neutral = np.abs(ch - 1).max(1) < 0.25
        if neutral.sum() < 1000:
            break
        m = px[neutral].mean(0)
        g = m[1] / m
    g = np.clip(g, 0.4, 3.5)
    log["wb_gains"] = [float(x) for x in g]
    return rgb * g


def tone(rgb, log, ev=0.0, sat=1.35):
    lum = rgb @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    gain = 0.18 / max(np.percentile(lum, 50), 1e-4) * 2 ** ev
    gain = min(gain, 0.97 / max(np.percentile(lum, 99.7), 1e-4) * 4)   # keep highlights within the rolloff
    log["gain"] = float(gain)
    rgb = rgb * gain
    lum = lum * gain
    # local tone: compress the base layer, keep detail
    base = box(np.log(lum + 1e-4), 24)
    detail = np.log(lum + 1e-4) - base
    newl = np.exp(base * 0.75 + detail * 1.15)
    newl = newl / (1 + newl / 4)                                   # soft highlight rolloff
    rgb = rgb * (newl / (lum + 1e-4))[..., None]
    m = rgb.mean(-1, keepdims=True)
    rgb = m + (rgb - m) * sat
    rgb = np.clip(rgb, 0, 1)
    return np.where(rgb <= 0.0031308, rgb * 12.92, 1.055 * rgb ** (1 / 2.4) - 0.055)


def sharpen(rgb, amount=0.5):
    out = np.empty_like(rgb)
    for c in range(3):
        out[..., c] = rgb[..., c] + amount * (rgb[..., c] - box(rgb[..., c], 1))
    return np.clip(out, 0, 1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("burst", help="folder with frame*.raw/bin")
    ap.add_argument("out")
    ap.add_argument("--size", default="7424x5568")
    ap.add_argument("--stride", type=int, default=0)
    ap.add_argument("--rotate", type=int, default=270, help="degrees clockwise")
    ap.add_argument("--ev", type=float, default=0.0)
    ap.add_argument("--frames", type=int, default=8)
    ap.add_argument("--single", action="store_true", help="skip merge (for comparison)")
    ap.add_argument("--cleanup", action="store_true", help="delete the burst folder afterwards")
    a = ap.parse_args()
    w, h = map(int, a.size.split("x"))
    stride = a.stride or w * 5 // 4
    t0 = time.time(); log = {}
    files = sorted(glob.glob(os.path.join(a.burst, "*.raw")) + glob.glob(os.path.join(a.burst, "*.bin")))[: a.frames]
    frames = [planes(load_raw(f, w, h, stride)) for f in files]
    ref = len(frames) // 2
    log["load_s"] = round(time.time() - t0, 1)
    p = frames[ref] if a.single else merge(frames, ref, log)
    log["merge_s"] = round(time.time() - t0, 1)
    rgb = np.stack([p[0], (p[1] + p[2]) / 2, p[3]], -1)
    rgb = sharpen(tone(white_balance(rgb, log), log, a.ev))
    img = Image.fromarray((rgb * 255 + 0.5).astype(np.uint8))
    if a.rotate:
        img = img.rotate(-a.rotate, expand=True)
    exif = None
    if os.path.exists(a.out):
        try:
            exif = Image.open(a.out).info.get("exif")
        except OSError:
            pass
    tmp = a.out + ".tmp.jpg"
    img.save(tmp, quality=93, **({"exif": exif} if exif else {}))
    os.replace(tmp, a.out)
    if a.cleanup:
        shutil.rmtree(a.burst, ignore_errors=True)
    log["total_s"] = round(time.time() - t0, 1)
    log["frames"] = len(frames)
    print(json.dumps(log))


if __name__ == "__main__":
    main()
