#!/usr/bin/env python3
"""Render the images used by the horizon conky.

    python3 render_images.py --tex DIR --out ../images [--lat 38 --lon -100]

--lat/--lon is the place you want featured in the middle of the visible
half-globe (your home, for instance).  DIR must contain equirectangular maps:
    earth-blue-marble.jpg  earth-night.jpg  clouds.png  moon_1024.jpg
(NASA Blue Marble / Black Marble, public domain; any 2:1 maps will do.)
Needs: numpy, Pillow.
"""
import argparse
import os
import numpy as np
from PIL import Image, ImageFilter

Image.MAX_IMAGE_PIXELS = None
SS = 2  # supersampling


def load(path, mode="RGB"):
    return np.asarray(Image.open(path).convert(mode), dtype=np.float32) / 255.0


def sample(tex, lon, lat):
    """Bilinear sample of an equirectangular texture (lon/lat in radians)."""
    h, w = tex.shape[:2]
    u = (lon / (2 * np.pi) + 0.5) % 1.0 * w - 0.5
    v = np.clip((0.5 - lat / np.pi) * h - 0.5, 0, h - 1)
    u0 = np.floor(u).astype(int)
    v0 = np.floor(v).astype(int)
    fu = (u - u0)[..., None]
    fv = (v - v0)[..., None]
    u1 = (u0 + 1) % w
    u0 %= w
    v1 = np.minimum(v0 + 1, h - 1)
    if tex.ndim == 2:
        tex = tex[..., None]
    out = (tex[v0, u0] * (1 - fu) * (1 - fv) + tex[v0, u1] * fu * (1 - fv)
           + tex[v1, u0] * (1 - fu) * fv + tex[v1, u1] * fu * fv)
    return out


def sphere(xn, yn, lat0, lon0):
    """Orthographic inverse. xn right, yn up, unit disc. Returns lon, lat, z, mask."""
    r2 = xn * xn + yn * yn
    mask = r2 <= 1.0
    z = np.sqrt(np.clip(1.0 - r2, 0, 1))
    lat = np.arcsin(np.clip(yn * np.cos(lat0) + z * np.sin(lat0), -1, 1))
    lon = lon0 + np.arctan2(xn, z * np.cos(lat0) - yn * np.sin(lat0))
    return lon, lat, z, mask


def save(arr, path, size):
    img = Image.fromarray((np.clip(arr, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA")
    img = img.resize(size, Image.LANCZOS)
    img.save(path, optimize=True)
    print("wrote", path, size)


def premult_safe(rgb, a):
    return np.dstack([rgb, a])


def render_earth(tex, out, lat, lon, R=400, pad=48):
    day = load(os.path.join(tex, "earth-blue-marble.jpg"))
    night = load(os.path.join(tex, "earth-night.jpg"))
    cl = Image.open(os.path.join(tex, "clouds.png"))
    clouds = np.asarray(cl.convert("RGBA"), dtype=np.float32) / 255.0
    clouds = clouds[..., 3] if clouds[..., 3].std() > 0.01 else clouds[..., :3].mean(-1)

    W, H = 2 * (R + pad), R + pad
    w, h, r = W * SS, H * SS, R * SS
    xs = (np.arange(w) + 0.5 - w / 2) / r
    ys = (h - (np.arange(h) + 0.5)) / r          # 0 at the bottom edge (horizon)
    xn, yn = np.meshgrid(xs, ys)
    # featured place sits half-way up the visible half: tilt the globe 30 deg
    lat0 = np.radians(lat - 30.0)
    lon0 = np.radians(lon)
    glon, glat, z, mask = sphere(xn, yn, lat0, lon0)
    rr = np.sqrt(xn * xn + yn * yn)
    edge = np.clip((1.0 - rr) * r + 0.5, 0, 1)   # antialiased disc alpha

    c_day = sample(day, glon, glat)
    c_cloud = sample(clouds, glon, glat)[..., 0]
    c_night = sample(night, glon, glat)

    # ---- day ----
    lx, ly, lz = -0.35, 0.55, 0.76               # soft light from upper left
    lam = np.clip(xn * lx + yn * ly + z * lz, 0, 1)
    shade = 0.42 + 0.72 * lam ** 0.8
    col = c_day ** 0.85 * 1.12
    cw = np.clip(c_cloud * 0.85, 0, 1)[..., None]
    col = col * (1 - cw) + cw
    col = col * shade[..., None]
    fres = (1 - z) ** 3                           # atmosphere haze near the limb
    haze = np.array([0.45, 0.70, 1.0])
    col = col * (1 - 0.65 * fres[..., None]) + haze * (0.75 * fres[..., None])
    # outer glow
    d = np.clip(rr - 1.0, 0, None) * R
    glow = np.exp(-d / 9.0) * 0.75 * (rr > 1.0)
    a = np.where(mask, edge, 0) + glow * (1 - np.where(mask, edge, 0))
    rgb = np.where(mask[..., None], col, haze)
    save(premult_safe(rgb, a), os.path.join(out, "earth_day.png"), (W, H))

    # ---- night ----
    lights = np.clip(c_night * 2.2 - 0.06, 0, 1) ** 0.9
    lum = c_day.mean(-1, keepdims=True)
    base = (c_day * 0.35 + lum * 0.65) * np.array([0.10, 0.15, 0.30]) * (0.45 + 0.55 * z[..., None])
    cwn = (c_cloud * 0.10)[..., None]
    col = base + cwn * np.array([0.5, 0.6, 0.9]) + lights * (1 - c_cloud[..., None] * 0.5)
    hazen = np.array([0.20, 0.38, 0.85])
    col = col * (1 - 0.5 * fres[..., None]) + hazen * (0.55 * fres[..., None])
    glow = np.exp(-d / 6.0) * 0.55 * (rr > 1.0)
    a = np.where(mask, edge, 0) + glow * (1 - np.where(mask, edge, 0))
    rgb = np.where(mask[..., None], col, hazen)
    save(premult_safe(rgb, a), os.path.join(out, "earth_night.png"), (W, H))


def render_moon(tex, out, R=150, pad=6):
    m = load(os.path.join(tex, "moon_1024.jpg"))
    S = 2 * (R + pad)
    s, r = S * SS, R * SS
    c = (np.arange(s) + 0.5 - s / 2) / r
    xn, yn = np.meshgrid(c, -c)
    lon, lat, z, mask = sphere(xn, yn, 0.0, 0.0)
    col = sample(m, lon, lat)
    col = np.clip((col - 0.08) * 1.55, 0, 1) ** 0.9          # contrast
    col = col * (0.80 + 0.20 * z[..., None]) * np.array([1.0, 0.985, 0.95])
    rr = np.sqrt(xn * xn + yn * yn)
    a = np.clip((1.0 - rr) * r + 0.5, 0, 1)
    save(premult_safe(col, a), os.path.join(out, "moon.png"), (S, S))


def render_sun(out, S=512, Rc=62):
    s = S * SS
    c = (np.arange(s) + 0.5 - s / 2) / SS
    x, y = np.meshgrid(c, c)
    rr = np.hypot(x, y)
    th = np.arctan2(y, x)
    core = np.clip(Rc - rr + 0.5, 0, 1)
    mu = np.sqrt(np.clip(1 - (rr / Rc) ** 2, 0, 1))
    disc = np.stack([np.ones_like(mu), 0.90 + 0.10 * mu, 0.55 + 0.40 * mu], -1)
    d = np.clip(rr - Rc, 0, None)
    rays = 0.5 + 0.5 * (0.55 * np.cos(12 * th) + 0.30 * np.cos(7 * th + 1.3) + 0.15 * np.cos(23 * th + 0.4))
    halo = 0.85 * np.exp(-d / 14.0) + 0.38 * np.exp(-d / 55.0) * (0.72 + 0.28 * rays)
    halo *= np.clip((S / 2 - rr) / 40.0, 0, 1)               # fade before the image edge
    hcol = np.stack([np.ones_like(d), 0.80 - 0.18 * np.clip(d / 150, 0, 1),
                     0.35 - 0.20 * np.clip(d / 150, 0, 1)], -1)
    a = core + (1 - core) * np.clip(halo, 0, 1)
    rgb = disc * core[..., None] + hcol * (1 - core[..., None])
    save(premult_safe(rgb, a), os.path.join(out, "sun.png"), (S, S))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--tex", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--lat", type=float, default=38.0)
    ap.add_argument("--lon", type=float, default=-100.0)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    render_earth(a.tex, a.out, a.lat, a.lon)
    render_moon(a.tex, a.out)
    render_sun(a.out)
