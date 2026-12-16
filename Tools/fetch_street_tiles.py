#!/usr/bin/env python3
"""Downloads only the map tiles ATLAS needs from a Protomaps daily build (OpenStreetMap data, ODbL).

The build is one 130 GB PMTiles file on a server that supports range requests, so this reads its
index and fetches just the tiles inside the areas listed in street_map_areas.json.

Usage: python3 -I fetch_street_tiles.py <build, e.g. 20261214> <areas.json> <cache-dir> [--plan]
       --plan prints how much would be downloaded, without downloading any tiles.
Format reference: https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md
"""
import concurrent.futures, gzip, json, math, os, struct, sys, time, urllib.request

def lonlat_to_tile(lon, lat, z):
    n = 1 << z
    x = int((lon + 180) / 360 * n)
    r = math.radians(max(min(lat, 85.05), -85.05))
    y = int((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n)
    return min(max(x, 0), n - 1), min(max(y, 0), n - 1)

def tile_id(z, x, y):
    """Position of a tile on the Hilbert curve, after all lower zooms."""
    acc = ((1 << (2 * z)) - 1) // 3
    d, s = 0, 1 << (z - 1) if z else 0
    while s > 0:
        rx = 1 if x & s else 0
        ry = 1 if y & s else 0
        d += s * s * ((3 * rx) ^ ry)
        if ry == 0:
            if rx == 1:
                x, y = s - 1 - (x & (s - 1)), s - 1 - (y & (s - 1))
            x, y = y, x
        x &= s - 1 if s > 1 else 0
        y &= s - 1 if s > 1 else 0
        s >>= 1
    return acc + d

class Archive:
    def __init__(self, url):
        self.url = url
        h = self.read(0, 127)
        assert h[:7] == b"PMTiles" and h[7] == 3, "not a PMTiles v3 archive"
        (self.root_off, self.root_len, self.meta_off, self.meta_len, self.leaf_off, self.leaf_len,
         self.data_off, self.data_len) = struct.unpack("<8Q", h[8:72])
        self.max_zoom = h[101]
        self.leaves = {}
        self.root = self.directory(self.root_off, self.root_len)

    def read(self, off, n, tries=4):
        req = urllib.request.Request(self.url, headers={"Range": f"bytes={off}-{off + n - 1}", "User-Agent": "pmtiles-extract"})
        for attempt in range(tries):
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    assert r.status == 206, f"server ignored the range request ({r.status})"
                    data = r.read()
                assert len(data) == n, "short read"
                return data
            except Exception:
                if attempt == tries - 1: raise
                time.sleep(1.5 * (attempt + 1))

    def directory(self, off, n):
        b = gzip.decompress(self.read(off, n)); p = 0
        def varint():
            nonlocal p
            r = s = 0
            while True:
                c = b[p]; p += 1
                r |= (c & 127) << s
                if c < 128: return r
                s += 7
        count = varint(); ids = []; last = 0
        for _ in range(count): last += varint(); ids.append(last)
        runs = [varint() for _ in range(count)]
        lens = [varint() for _ in range(count)]
        offs = []
        for i in range(count):
            v = varint()
            offs.append(offs[-1] + lens[i - 1] if v == 0 and i else v - 1)
        return ids, runs, lens, offs

    def find(self, tid):
        d = self.root
        for _ in range(4):
            ids, runs, lens, offs = d
            lo, hi = 0, len(ids) - 1
            while lo <= hi:
                m = (lo + hi) // 2
                if ids[m] <= tid: lo = m + 1
                else: hi = m - 1
            if hi < 0: return None
            if runs[hi] == 0:
                key = (offs[hi], lens[hi])
                if key not in self.leaves: self.leaves[key] = self.directory(self.leaf_off + offs[hi], lens[hi])
                d = self.leaves[key]
                continue
            return (self.data_off + offs[hi], lens[hi]) if tid < ids[hi] + runs[hi] else None

def boxes(area):
    """An area is a "bbox", or everything within "km" of some "points" [lat, lon], or of a "line"."""
    if "bbox" in area: return [area["bbox"]]
    points = area.get("points") or area["line"]
    if "line" in area:
        dense = []
        for (a, b), (c, d) in zip(points, points[1:]):
            steps = max(1, math.ceil(math.hypot(c - a, (d - b) * math.cos(math.radians(a))) * 111 / area["km"]))
            dense += [(a + (c - a) * i / steps, b + (d - b) * i / steps) for i in range(steps + 1)]
        points = dense
    result = []
    for lat, lon in points:
        dy = area["km"] / 111; dx = dy / math.cos(math.radians(lat))
        result.append((lon - dx, lat - dy, lon + dx, lat + dy))
    return result

def wanted(areas):
    tiles = {}
    for a, (w, s, e, n) in ((a, box) for a in areas for box in boxes(a)):
        for z in range(a["minzoom"], a["maxzoom"] + 1):
            x0, y0 = lonlat_to_tile(w, n, z); x1, y1 = lonlat_to_tile(e, s, z)
            for x in range(x0, x1 + 1):
                for y in range(y0, y1 + 1): tiles.setdefault((z, x, y), a["name"])
    return tiles

def main():
    build, areas_path, cache = sys.argv[1:4]
    plan = "--plan" in sys.argv
    areas = json.load(open(areas_path))["areas"]
    ar = Archive(f"https://build.protomaps.com/{build}.pmtiles")
    todo, sizes = [], {}
    for (z, x, y), name in sorted(wanted(areas).items()):
        hit = ar.find(tile_id(z, x, y))
        if hit:
            todo.append((z, x, y, *hit))
            c, b = sizes.get((name, z), (0, 0)); sizes[(name, z)] = (c + 1, b + hit[1])
    for (name, z), (c, b) in sorted(sizes.items()): print(f"{name:24} z{z:<3}{c:6} tiles {b / 1e6:8.2f} MB")
    print(f"total {len(todo)} tiles, {sum(t[4] for t in todo) / 1e6:.1f} MB ({len(ar.leaves)} index pages read)")
    if plan: return
    def get(t):
        z, x, y, off, n = t
        path = os.path.join(cache, build, f"{z}-{x}-{y}.mvt")
        if os.path.exists(path): return
        data = gzip.decompress(ar.read(off, n))
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path + ".part", "wb") as f: f.write(data)
        os.replace(path + ".part", path)
    with concurrent.futures.ThreadPoolExecutor(8) as ex: list(ex.map(get, todo))
    print("done")

if __name__ == "__main__": main()
