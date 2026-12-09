#!/usr/bin/env python3
"""Builds ATLAS's bundled offline world map (world.atlasmap) from Natural Earth
1:50m Admin-0 countries GeoJSON (public domain, https://www.naturalearthdata.com).

Usage: python3 -I build_world_map.py <ne_50m_admin_0_countries.geojson> <output.atlasmap>

Binary format (little endian):
  "ATLM" magic, u8 version=1, u16 countryCount
  per country: 2 bytes ISO-3166 alpha-2 ("--" if unknown), u8 nameLength, name (UTF-8),
               i16 labelLon*100, i16 labelLat*100, u8 labelRank,
               two levels of detail (low, high), each: u16 ringCount,
               per ring: u16 pointCount, then pointCount * (i16 lon*100, i16 lat*100)
"""
import json, struct, sys, math

def dp(points, tol):
    if len(points) < 3:
        return points
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        a, b = stack.pop()
        ax, ay = points[a]; bx, by = points[b]
        dx, dy = bx - ax, by - ay
        norm = math.hypot(dx, dy)
        best, idx = -1.0, -1
        for i in range(a + 1, b):
            px, py = points[i]
            if norm == 0:
                d = math.hypot(px - ax, py - ay)
            else:
                d = abs(dy * px - dx * py + bx * ay - by * ax) / norm
            if d > best:
                best, idx = d, i
        if best > tol and idx > 0:
            keep[idx] = True
            stack.append((a, idx)); stack.append((idx, b))
    return [p for p, k in zip(points, keep) if k]

def area(ring):
    s = 0.0
    for i in range(len(ring)):
        x1, y1 = ring[i]; x2, y2 = ring[(i + 1) % len(ring)]
        s += x1 * y2 - x2 * y1
    return abs(s) / 2

def rings_for(geom):
    if geom['type'] == 'Polygon':
        return [r for r in geom['coordinates']]
    return [r for poly in geom['coordinates'] for r in poly]

def lod(rings, tol, min_area):
    out = []
    for r in rings:
        if area(r) < min_area:
            continue
        s = dp(r, tol)
        if len(s) >= 4:
            out.append(s)
    return out

def q(v):
    return max(-32767, min(32767, int(round(v * 100))))

def main(src, dst):
    feats = json.load(open(src))['features']
    buf = bytearray(b'ATLM') + struct.pack('<BH', 1, len(feats))
    total = [0, 0]
    for f in feats:
        p = f['properties']
        iso = p.get('ISO_A2_EH') or p.get('ISO_A2') or '--'
        if len(iso) != 2 or not iso.isalpha():
            iso = '--'
        name = (p.get('NAME') or '').encode('utf-8')[:255]
        rings = rings_for(f['geometry'])
        levels = [lod(rings, 0.12, 0.05), lod(rings, 0.015, 0.0)]
        buf += iso.encode('ascii') + struct.pack('<B', len(name)) + name
        buf += struct.pack('<hhB', q(p.get('LABEL_X', 0)), q(p.get('LABEL_Y', 0)), int(p.get('LABELRANK', 9)))
        for li, rs in enumerate(levels):
            buf += struct.pack('<H', len(rs))
            for r in rs:
                buf += struct.pack('<H', len(r))
                for x, y in r:
                    buf += struct.pack('<hh', q(x), q(y))
                total[li] += len(r)
    open(dst, 'wb').write(buf)
    print(f'{len(feats)} countries, low={total[0]} pts, high={total[1]} pts, {len(buf)/1024:.0f} KB')

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
