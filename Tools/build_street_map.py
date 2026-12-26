#!/usr/bin/env python3
"""Packs the tiles downloaded by fetch_street_tiles.py into streets.atlasmap, Atlas's offline street map.

Usage: python3 -I build_street_map.py <tile-dir, e.g. cache/20261214> <areas.json> <output.atlasmap>

Input: Protomaps basemap tiles (Mapbox Vector Tiles), made from OpenStreetMap data.
Output contains OpenStreetMap data, (c) OpenStreetMap contributors, under the ODbL.

Only what Atlas draws is kept, with English names where OpenStreetMap has them.

Binary format (little endian, varint = LEB128, zigzag for signed):
  "ATSM", u8 version=1, u32 tileCount
  per tile: u8 z, u32 x, u32 y, u32 offset, u32 length        sorted by z, x, y; offsets from file start
  per tile body (raw deflate):
    u8 shapeGroupCount; per group: u8 class, varint partCount,
        per part: varint pointCount, then points as zigzag deltas from the previous point of the group
    varint labelCount; per label: u8 kind, u8 minZoom*8, u8 priority (0 = most important),
        u8 angle (0...180 degrees in 180 steps, 255 = level), u16 x, u16 y, u8 byteCount, name (UTF-8)
  Coordinates run 0...2048 across a tile and may go slightly outside it.
"""
import importlib.util, json, math, os, struct, sys, zlib

EXTENT = 2048
(LAND, FARM, BUILT, GREEN, SAND, PAVED, WATER, RIVER, BUILDING, RUNWAY, TAXIWAY,
 PATH, SERVICE, MINOR, MEDIUM, MAJOR, HIGHWAY, RAIL, BORDER, ICE) = range(20)
AREAS = {LAND, FARM, BUILT, GREEN, SAND, PAVED, WATER, BUILDING, ICE}
(CITY, DISTRICT, NEIGHBOURHOOD, STATION, PARK, WATERNAME, ROADNAME, AIRPORT) = range(8)

LANDUSE = {}
for k in "farmland orchard vineyard allotments".split(): LANDUSE[k] = FARM
for k in ("aerodrome airfield industrial military naval_base railway commercial retail school university college "
          "hospital kindergarten").split(): LANDUSE[k] = BUILT
for k in ("park garden forest wood grass grassland meadow scrub golf_course cemetery recreation_ground "
          "pitch playground zoo wetland village_green").split(): LANDUSE[k] = GREEN
for k in "beach sand".split(): LANDUSE[k] = SAND
for k in "pedestrian platform pier".split(): LANDUSE[k] = PAVED

LANDUSE["glacier"] = ICE
# Broad land cover, used instead of land use in the widest views (tile zoom 7 and below).
LANDCOVER = {"forest": GREEN, "farmland": FARM, "grassland": FARM, "scrub": FARM, "barren": SAND, "glacier": ICE, "urban_area": BUILT}
WIDE = 7

# ---- Vector tile reading

def varint(b, p):
    r = s = 0
    while True:
        c = b[p]; p += 1
        r |= (c & 127) << s
        if c < 128: return r, p
        s += 7

def fields(b):
    p, end = 0, len(b)
    while p < end:
        k, p = varint(b, p)
        w = k & 7
        if w == 0: v, p = varint(b, p)
        elif w == 2:
            n, p = varint(b, p); v = b[p:p + n]; p += n
        elif w == 5: v = b[p:p + 4]; p += 4
        else: v = b[p:p + 8]; p += 8
        yield k >> 3, v

def value(b):
    for f, v in fields(b):
        if f == 1: return v.decode("utf8")
        if f == 2: return struct.unpack("<f", v)[0]
        if f == 3: return struct.unpack("<d", v)[0]
        if f == 6: return (v >> 1) ^ -(v & 1)
        if f == 7: return bool(v)
        return v

def packed(b):
    out, p = [], 0
    while p < len(b):
        v, p = varint(b, p); out.append(v)
    return out

def geometry(cmds, scale):
    parts, cur, x, y, i = [], [], 0, 0, 0
    while i < len(cmds):
        op, n = cmds[i] & 7, cmds[i] >> 3; i += 1
        if op == 7: continue
        for _ in range(n):
            x += (cmds[i] >> 1) ^ -(cmds[i] & 1); y += (cmds[i + 1] >> 1) ^ -(cmds[i + 1] & 1); i += 2
            if op == 1:
                if cur: parts.append(cur)
                cur = []
            cur.append((round(x * scale), round(y * scale)))
    if cur: parts.append(cur)
    return parts

def layers(b):
    for f, l in fields(b):
        if f != 3: continue
        name, extent, keys, vals, feats = "", 4096, [], [], []
        for g, v in fields(l):
            if g == 1: name = v.decode()
            elif g == 2: feats.append(v)
            elif g == 3: keys.append(v.decode())
            elif g == 4: vals.append(value(v))
            elif g == 5: extent = v
        def read(feats=feats, keys=keys, vals=vals, extent=extent):
            for ft in feats:
                kind, tags, geo = 0, [], b""
                for g, v in fields(ft):
                    if g == 2: tags = packed(v)
                    elif g == 3: kind = v
                    elif g == 4: geo = v
                attrs = {keys[tags[i]]: vals[tags[i + 1]] for i in range(0, len(tags), 2)}
                yield kind, attrs, lambda geo=geo: geometry(packed(geo), EXTENT / extent)
        yield name, read()

# ---- Leaving out what can't be seen (a tile is shown about 512 points wide, so 4 units = 1 point)

def area_of(p):
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1]))) / 2

def simplified(p, tolerance):
    """Douglas-Peucker: drops points closer than `tolerance` units to the line without them."""
    if len(p) < 3: return p
    keep = [False] * len(p); keep[0] = keep[-1] = True
    stack = [(0, len(p) - 1)]
    while stack:
        a, b = stack.pop()
        (ax, ay), (bx, by) = p[a], p[b]
        dx, dy = bx - ax, by - ay; n = math.hypot(dx, dy)
        far, at = tolerance, 0
        for i in range(a + 1, b):
            x, y = p[i][0] - ax, p[i][1] - ay
            d = abs(dx * y - dy * x) / n if n else math.hypot(x, y)
            if d > far: far, at = d, i
        if at: keep[at] = True; stack += [(a, at), (at, b)]
    return [q for q, k in zip(p, keep) if k]

# ---- Choosing what to keep

def english(a):
    """English name, or the local one when it is already in Latin script."""
    n = a.get("name:en") or a.get("name") or ""
    n = n.split(";")[0].strip()
    return n if n and all(ord(c) < 0x250 or c in "’‘–" for c in n) and len(n) <= 40 else ""

def road_class(a, z):
    k, d = a.get("kind"), a.get("kind_detail") or ""
    if z < 5: return None
    if k == "aeroway": return RUNWAY if d == "runway" else TAXIWAY if z >= 12 else None
    if a.get("is_tunnel") and (z >= 13 or k == "rail"): return None
    if k == "rail": return RAIL if d in ("rail", "light_rail", "monorail", "narrow_gauge") and not a.get("service") else None
    link = d.endswith("_link")
    if k == "highway": return MAJOR if link else HIGHWAY
    if k == "major_road":
        if d.startswith(("trunk", "primary")): return MEDIUM if link else MAJOR
        return MINOR if link else MEDIUM
    if k == "minor_road": return SERVICE if d in ("service", "driveway", "parking_aisle", "alley") else MINOR
    if k == "path": return (MINOR if d == "pedestrian" else PATH) if z >= 14 and d not in ("crossing", "corridor", "sidewalk") else None
    return None

def road_label_spot(part):
    """Middle of the straightest place on a road long enough for its name: (x, y, angle) or None."""
    lengths = [math.dist(a, b) for a, b in zip(part, part[1:])]
    total = sum(lengths)
    if total < 420: return None
    def at(d):
        for (a, b), l in zip(zip(part, part[1:]), lengths):
            if d <= l and l > 0: return a[0] + (b[0] - a[0]) * d / l, a[1] + (b[1] - a[1]) * d / l
            d -= l
        return part[-1]
    best = None
    for i in range(5):
        c = total * (0.3 + 0.1 * i)
        p, q, m = at(c - 190), at(c + 190), at(c)
        chord = math.dist(p, q)
        if chord < 365 or not (0 < m[0] < EXTENT and 0 < m[1] < EXTENT): continue
        if best is None or chord > best[0]: best = (chord, m, math.degrees(math.atan2(q[1] - p[1], q[0] - p[0])) % 180)
    return best and (best[1][0], best[1][1], best[2])

def convert(data, z):
    groups, labels, road_names = {}, [], {}
    soft = {FARM, BUILT, GREEN, SAND, PAVED, ICE}
    def add(cls, parts, area):
        for p in parts:
            if cls != BUILDING:
                if area and cls != LAND and area_of(p) < (90 if z >= 14 else 160 if cls == WATER else 260): continue
                p = simplified(p, 3 if cls in soft and z <= 13 else 1.5)
            q = [p[0]]
            for pt in p[1:]:
                if pt != q[-1]: q.append(pt)
            if area and len(q) > 2 and q[0] == q[-1]: q.pop()
            if len(q) >= (3 if area else 2): groups.setdefault(cls, []).append(q)
    def label(kind, a, pt, priority, min_zoom=None):
        n = english(a)
        if n and 0 <= pt[0] < EXTENT and 0 <= pt[1] < EXTENT:
            labels.append((kind, float(min_zoom if min_zoom is not None else a.get("min_zoom", z)), priority, 255, *pt, n))
    for layer, feats in layers(data):
        for t, a, geo in feats:
            k = a.get("kind")
            if layer == "earth" and t == 3: add(LAND, geo(), True)
            elif layer == "landcover" and z <= WIDE and t == 3 and k in LANDCOVER: add(LANDCOVER[k], geo(), True)
            elif layer == "landuse" and z > WIDE and t == 3 and k in LANDUSE: add(LANDUSE[k], geo(), True)
            elif layer == "water":
                if t == 3: add(WATER, geo(), True)
                elif t == 2 and (k in ("river", "canal") or z >= 14): add(RIVER, geo(), False)
                elif t == 1 and k not in ("swimming_pool", "fountain"): label(WATERNAME, a, geo()[0][0], 2)
            elif layer == "buildings" and t == 3 and z >= 14 and k == "building": add(BUILDING, geo(), True)
            elif layer == "boundaries" and (k == "country" or k == "region" and z >= 6) and z <= 10: add(BORDER, geo(), False)
            elif layer == "roads" and t == 2:
                c = road_class(a, z)
                if c is None: continue
                parts = geo(); add(c, parts, False)
                if z >= 13 and c in (HIGHWAY, MAJOR, MEDIUM, MINOR) and english(a):
                    for p in parts:
                        spot = road_label_spot(p)
                        if spot: road_names.setdefault(english(a), []).append((c, spot))
            elif layer == "places" and t == 1:
                pt = geo()[0][0]
                if k == "locality": label(CITY, a, pt, max(0, 14 - int(a.get("population_rank", 0))))
                elif k == "macrohood": label(DISTRICT, a, pt, 10)
                elif k == "neighbourhood": label(NEIGHBOURHOOD, a, pt, 20)
            elif layer == "pois" and t == 1:
                if k == "station": label(STATION, a, geo()[0][0], 8)
                elif k in ("park", "garden"): label(PARK, a, geo()[0][0], 9)
                elif k == "aerodrome": label(AIRPORT, a, geo()[0][0], 1)
    for name, spots in road_names.items():
        c, (x, y, angle) = max(spots, key=lambda s: s[0])
        labels.append((ROADNAME, 13.5 if c >= MAJOR else 14.3 if c == MEDIUM else 15.3, 30 - c, round(angle) % 180, round(x), round(y), name))
    return groups, labels

# ---- Writing

def put_varint(out, v):
    while v > 127: out.append(v & 127 | 128); v >>= 7
    out.append(v)

def encode(groups, labels):
    out = bytearray([len(groups)])
    for cls in sorted(groups):
        out.append(cls); put_varint(out, len(groups[cls]))
        x = y = 0
        for part in groups[cls]:
            put_varint(out, len(part))
            for px, py in part:
                dx, dy = px - x, py - y
                put_varint(out, (dx << 1) ^ (dx >> 31)); put_varint(out, (dy << 1) ^ (dy >> 31))
                x, y = px, py
    put_varint(out, len(labels))
    for kind, mz, priority, angle, x, y, name in sorted(labels, key=lambda l: (l[2], l[6])):
        n = name.encode()
        out += struct.pack("<BBBBHHB", kind, min(255, round(mz * 8)), min(priority, 255), angle, x, y, len(n)) + n
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    return c.compress(bytes(out)) + c.flush()

def main():
    src, areas_path, dest = sys.argv[1:4]
    spec = importlib.util.spec_from_file_location("fetch", os.path.join(os.path.dirname(os.path.abspath(__file__)), "fetch_street_tiles.py"))
    fetch = importlib.util.module_from_spec(spec); spec.loader.exec_module(fetch)
    areas = [a for a in json.load(open(areas_path))["areas"] if not a.get("tracing_only")]
    tiles, by_zoom = [], {}
    for z, x, y in sorted(fetch.wanted(areas)):
        path = os.path.join(src, f"{z}-{x}-{y}.mvt")
        if not os.path.exists(path): continue  # Open sea has no tile.
        tiles.append((z, x, y, encode(*convert(open(path, "rb").read(), z))))
    tiles.sort()
    offset = 9 + 17 * len(tiles)
    with open(dest, "wb") as f:
        f.write(b"ATSM" + struct.pack("<BI", 1, len(tiles)))
        for z, x, y, body in tiles:
            f.write(struct.pack("<BIIII", z, x, y, offset, len(body))); offset += len(body)
            c, b = by_zoom.get(z, (0, 0)); by_zoom[z] = (c + 1, b + len(body))
        for t in tiles: f.write(t[3])
    for z, (c, b) in sorted(by_zoom.items()): print(f"z{z:<3}{c:5} tiles {b / 1e6:7.2f} MB")
    print(f"{dest}: {offset / 1e6:.1f} MB")

if __name__ == "__main__": main()
