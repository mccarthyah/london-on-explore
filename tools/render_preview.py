#!/usr/bin/env python3
"""
NOTE: the in-game ground palette is now chosen from a per-chunk paved-proximity
raster (sidewalk / frontage / block interior) that this offline mirror does not
model, so its ground swatches are indicative only. The real regression check for
"the ground is grey" is tools/role_check.gd, which measures the albedo spread of
the emitted chunk mesh.
Rasterise build/preview.tsv into top-down PNGs (pure stdlib, no PIL/numpy).

    tools/dump_preview.gd  ->  build/preview.tsv  ->  tools/render_preview.py

usage: tools/render_preview.py [in.tsv] [outdir]
"""
import math
import os
import struct
import sys
import zlib

OUTDOORS = (
    ("preview-city.png", (-14200, 10600, -11100, 7900), 1760, 1280),
    ("preview-downtown.png", (-2500, 2500, -2300, 2100), 1250, 1250),
    ("preview-river.png", (-4600, 3200, -2800, 2000), 1400, 1320),
)


def read(path):
    water, roads, parks, buildings, pois = [], [], [], [], []
    grows = []
    with open(path) as fh:
        for line in fh:
            if line.startswith('#'):
                continue
            p = line.rstrip('\n').split('\t')
            if len(p) < 7:
                continue
            tag = p[0]
            try:
                if tag in ('W', 'WL'):
                    water.append((p[1], float(p[2]), tag == 'WL', float(p[3]), float(p[4])))
                elif tag == 'R':
                    roads.append((p[1], float(p[2]), float(p[3]), float(p[4]), float(p[5])))
                elif tag == 'P':
                    parks.append((p[1], float(p[2]), float(p[3]), float(p[4]), float(p[5]), p[6]))
                elif tag == 'B':
                    buildings.append((float(p[2]), float(p[3]), float(p[4]), float(p[5]), float(p[6])))
                elif tag == 'G':
                    grows.append((float(p[2]), float(p[3]), float(p[4]), int(p[5]), float(p[6])))
                elif tag == 'O':
                    pois.append((p[1], float(p[2]), float(p[3]), float(p[4]), p[6]))
            except ValueError:
                continue
    xs = sorted({g[0] for g in grows})
    ys = sorted({g[1] for g in grows})
    sx = (xs[-1] - xs[0]) / max(1, len(xs) - 1) if len(xs) > 1 else 60.0
    sy = (ys[-1] - ys[0]) / max(1, len(ys) - 1) if len(ys) > 1 else 60.
    grid = {}
    for x, y, dens, opent, elev in grows:
        grid[(round((x - xs[0]) / sx), round((y - ys[0]) / sy))] = (dens, opent, elev)
    return water, roads, parks, buildings, pois, (grid, xs[0], ys[0], sx, sy, len(xs), len(ys))


class Canvas:
    def __init__(self, w, h, x0, x1, y0, y1, bg=(12, 16, 14)):
        self.w, self.h = w, h
        self.x0, self.y0 = x0, y0
        self.sx = w / (x1 - x0)
        self.sy = h / (y1 - y0)
        self.buf = bytearray(bytes(bg) * (w * h))

    def put(self, x, y, col, alpha=1.0):
        if x < 0 or y < 0 or x >= self.w or y >= self.h:
            return
        i = (y * self.w + x) * 3
        if alpha >= 1.0:
            self.buf[i] = col[0]
            self.buf[i + 1] = col[1]
            self.buf[i + 2] = col[2]
        else:
            for k in range(3):
                self.buf[i + k] = int(self.buf[i + k] * (1 - alpha) + col[k] * alpha)

    def px(self, x, y):
        return int((x - self.x0) * self.sx), int((y - self.y0) * self.sy)

    def dot(self, cx, cy, rad, col):
        if rad <= 0:
            self.put(cx, cy, col)
            return
        for oy in range(-rad, rad + 1):
            base = (cy + oy) * self.w
            if cy + oy < 0 or cy + oy >= self.h:
                continue
            for ox in range(-rad, rad + 1):
                if ox * ox + oy * oy <= rad * rad:
                    self.put(cx + ox, cy + oy, col)

    def line(self, x0, y0, x1, y1, col, width=1.0):
        ax, ay = self.px(x0, y0)
        bx, by = self.px(x1, y1)
        steps = max(abs(bx - ax), abs(by - ay))
        rad = max(0, int(round(width * min(self.sx, self.sy) * 0.5)))
        if steps == 0:
            self.dot(ax, ay, rad, col)
            return
        dx = (bx - ax) / steps
        dy = (by - ay) / steps
        for i in range(steps + 1):
            self.dot(int(ax + dx * i), int(ay + dy * i), rad, col)

    def poly(self, pts, col):
        if len(pts) < 3:
            return
        ps = [self.px(x, y) for x, y in pts]
        ys = [q[1] for q in ps]
        for y in range(max(0, min(ys)), min(self.h - 1, max(ys)) + 1):
            xs = []
            n = len(ps)
            for i in range(n):
                ax, ay = ps[i]
                bx, by = ps[(i + 1) % n]
                if (ay > y) != (by > y) and by != ay:
                    xs.append(ax + (bx - ax) * (y - ay) / (by - ay))
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                for x in range(max(0, int(xs[i])), min(self.w - 1, int(xs[i + 1])) + 1):
                    self.put(x, y, col)

    def rect(self, cx, cy, w, h, col):
        x, y = self.px(cx, cy)
        hw = max(1, int(round(w * self.sx * 0.5)))
        hh = max(1, int(round(h * self.sy * 0.5)))
        for oy in range(-hh, hh + 1):
            for ox in range(-hw, hw + 1):
                self.put(x + ox, y + oy, col)


def write_png(path, w, h, buf):
    stride = w * 3
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw += buf[y * stride:(y + 1) * stride]

    def chunk(t, d):
        c = t + d
        return struct.pack('>I', len(d)) + c + struct.pack('>I', zlib.crc32(c) & 0xffffffff)

    with open(path, 'wb') as fh:
        fh.write(b'\x89PNG\r\n\x1a\n')
        fh.write(chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)))
        fh.write(chunk(b'IDAT', zlib.compress(bytes(raw), 6)))
        fh.write(chunk(b'IEND', b''))


# Albedo tables below mirror _ground_base() / _emit_strips() in scripts/city_world.gd,
# and shade() mirrors the game's lighting: sun 1.45 with Lambert NdotL, sky ambient
# 0.30, filmic tonemap, sRGB encode. Keeping them in sync is the point: this is the
# only way to see a material regression without a GPU.
SUN = 1.45
AMBI = 0.30
SUN_DIR = (-0.45, -0.62)      # x, z of the light's horizontal direction, pointing away
LIGHT_TINT = (0.58, 0.68, 0.88)


def shade(alb, dzdx, dzdz, y_off=0.0):
    # normal from the terrain gradient
    # relief here is gentle (gradients ~0.01), so exaggerate for a readable hillshade
    nx = -dzdx * 18.0
    nz = -dzdz * 18.0
    ny = 1.0
    ln = (nx * nx + ny * ny + nz * nz) ** 0.5
    ndotl = max(0.0, (nx * SUN_DIR[0] + ny * 0.72 + nz * SUN_DIR[1]) / ln)
    lit = SUN * ndotl + AMBI
    out = []
    for i in range(3):
        v = alb[i] * lit * (1.0 if i != 1 else 1.0)
        v = v * (LIGHT_TINT[i] * 0.5 + 0.75)
        v = v / (1.0 + v)                      # filmic-ish shoulder
        v = max(0.0, min(1.0, v)) ** (1.0 / 2.2)
        out.append(int(max(0, min(255, round(v * 255)))))
    return tuple(out)


def ground_alb(dens, opent, nz=0.5, nz2=0.5, c=0.5):
    if opent == 3:
        return (0.165, 0.170, 0.160)
    if opent == 2:
        return (0.120, 0.220, 0.095)
    if opent == 1:
        return (0.120, 0.245, 0.090)
    if dens < 0.05:
        f = [(0.20, 0.19, 0.09), (0.13, 0.22, 0.09), (0.26, 0.24, 0.13),
             (0.11, 0.19, 0.08), (0.19, 0.16, 0.10), (0.16, 0.24, 0.11)]
        return f[int(c * 5.99) % 6]
    if dens < 0.30:
        return (0.150, 0.212, 0.127)
    return (0.130, 0.165, 0.130)


ROAD = {
    "motorway": (0.090, 0.090, 0.110),
    "arterial": (0.110, 0.110, 0.130),
    "rail": (0.190, 0.160, 0.130),
    "runway": (0.300, 0.310, 0.330),
    "street": (0.130, 0.130, 0.150),
}
VERGE = (0.310, 0.290, 0.240)
LINE = (0.660, 0.620, 0.400)


def ramp(v, a, b):
    v = max(0.0, min(1.0, v))
    return tuple(int(a[i] + (b[i] - a[i]) * v) for i in range(3))


def render(data, out, box, w, h):
    water, roads, parks, buildings, pois, gridpack = data
    grid, gminx, gminy, gsx, gsy, gnx, gny = gridpack
    x0, x1, y0, y1 = box
    c = Canvas(w, h, x0, x1, y0, y1)
    fields = [(92, 84, 54), (72, 96, 50), (110, 100, 62), (58, 86, 48), (86, 78, 46), (98, 92, 60)]
    for i in range(max(0, int((x0 - gminx) / gsx) - 1), min(gnx, int((x1 - gminx) / gsx) + 2)):
        for j in range(max(0, int((y0 - gminy) / gsy) - 1), min(gny, int((y1 - gminy) / gsy) + 2)):
            cell = grid.get((i, j))
            if not cell:
                continue
            dens, opent, elev = cell
            nxt = grid.get((i + 1, j))
            ny = grid.get((i, j + 1))
            nxt2 = grid.get((i - 1, j))
            ny2 = grid.get((i, j - 1))
            gx = (nxt[2] - elev) / gsx if nxt else 0.0
            gz = (ny[2] - elev) / gsy if ny else 0.0
            if nxt2:
                gx = 0.5 * gx + 0.5 * (elev - nxt2[2]) / gsx
            if ny2:
                gz = 0.5 * gz + 0.5 * (elev - ny2[2]) / gsy
            hh = ((i * 73856093) ^ (j * 19349663)) & 0xffff
            col = shade(ground_alb(dens, opent, 0.5, 0.5, hh / 65535.0), gx, gz)
            px0, py0 = c.px(gminx + i * gsx, gminy + j * gsy)
            cw = max(1, int(gsx * c.sx))
            ch = max(1, int(gsy * c.sy))
            for yy in range(py0, min(h, py0 + ch)):
                for xx in range(px0, min(w, px0 + cw)):
                    c.put(xx, yy, col)
    for cls, ax, ay, bx, by, _n in parks:
        c.line(ax, ay, bx, by, (72, 132, 72) if cls == 'park' else (118, 126, 96), 0.5)
    order = {'rail': 0, 'runway': 1, 'street': 2, 'arterial': 3, 'motorway': 4}
    widths = {'rail': 3.5, 'runway': 42.0, 'street': 9.0, 'arterial': 17.0, 'motorway': 26.0}
    cols = {'rail': (64, 56, 48), 'runway': (156, 158, 162), 'street': (82, 82, 88),
            'arterial': (102, 102, 108), 'motorway': (172, 150, 84)}
    verge_w = {"motorway": 52.0, "arterial": 41.0, "rail": 26.0, "runway": 76.0, "street": 25.0}
    for cls, ax, ay, bx, by in sorted(roads, key=lambda r: order.get(r[0], 2)):
        c.line(ax, ay, bx, by, shade(VERGE, 0, 0), verge_w.get(cls, 25.0))
    for cls, ax, ay, bx, by in sorted(roads, key=lambda r: order.get(r[0], 2)):
        c.line(ax, ay, bx, by, shade(ROAD.get(cls, (0.13, 0.13, 0.15)), 0, 0), widths.get(cls, 9.0))
    for cls, ax, ay, bx, by in roads:
        if cls in ("motorway", "arterial"):
            c.line(ax, ay, bx, by, shade(LINE, 0, 0), 2.2)
    chains = {}
    for name, wd, lake, x, y in water:
        chains.setdefault((name, lake, wd), []).append((x, y))
    for (name, lake, wd), pts in chains.items():
        if lake:
            c.poly(pts, (30, 76, 98))
        else:
            for i in range(len(pts) - 1):
                c.line(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], (28, 70, 92), wd)
            for i in range(len(pts) - 1):
                c.line(pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], (48, 106, 130), wd * 0.45)
    for x, z, bw, bd, bh in buildings:
        if not (x0 - 60 <= x <= x1 + 60 and y0 - 60 <= z <= y1 + 60):
            continue
        t = min(1.0, max(0.0, bh / 95.0))
        c.rect(x, z, bw, bd, shade((0.30 + 0.34 * t, 0.30 + 0.34 * t, 0.29 + 0.36 * t), 0, 0))
    for cls, x, y, hh, name in pois:
        c.dot(*c.px(x, y), 3, (255, 212, 118))
    write_png(out, w, h, c.buf)
    print('wrote %s (%d bytes)' % (out, os.path.getsize(out)))


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else 'build/preview.tsv'
    outdir = sys.argv[2] if len(sys.argv) > 2 else 'build'
    os.makedirs(outdir, exist_ok=True)
    data = read(src)
    print('read %s: %d buildings, %d road segs, %d water pts' % (src, len(data[3]), len(data[1]), len(data[0])))
    for name, box, w, h in OUTDOORS:
        render(data, os.path.join(outdir, name), box, w, h)


if __name__ == '__main__':
    main()
