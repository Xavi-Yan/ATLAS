#!/usr/bin/env python3
"""Makes the sample drives and train rides follow real roads and tracks, for sample_routes.json.

Finds the shortest way along OpenStreetMap roads (or railways) through the rough points in the
seeder. Run again after changing a sample route. Usage, from the repository root:
  python3 -I Tools/trace_routes.py <tile-dir, e.g. cache/20261214> Atlas/Resources/SampleData/sample_routes.json
"""
import heapq, importlib.util, json, math, os, sys

def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join("Tools", name + ".py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m

fetch, build = load("fetch_street_tiles"), load("build_street_map")
GRID = 10  # metres; points this close are treated as one, which joins lines across tile edges

def to_lonlat(x, y):
    return x * 360 - 180, math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * y))))

def km(a, b):
    return math.hypot((a[0] - b[0]) * math.cos(math.radians((a[1] + b[1]) / 2)), a[1] - b[1]) * 111.2

def graph(tiles, src, z, mode, nodes, edges, factor=1):
    """Adds the lines of one zoom level. A `factor` above 1 makes them a second choice."""
    def node(p):
        lat = p[1]; key = (round(p[0] * 111200 * math.cos(math.radians(round(lat, 1))) / GRID), round(lat * 111200 / GRID))
        nodes.setdefault(key, p); return key
    for tz, x, y in tiles:
        path = os.path.join(src, f"{tz}-{x}-{y}.mvt")
        if tz != z or not os.path.exists(path): continue
        for layer, feats in build.layers(open(path, "rb").read()):
            if layer != "roads": continue
            for t, a, geo in feats:
                kind, detail = a.get("kind"), a.get("kind_detail") or ""
                if mode == "train":
                    if kind != "rail" or detail != "rail" or a.get("service"): continue
                    cost = 1
                else:
                    if kind not in ("highway", "major_road"): continue
                    cost = 1 if kind == "highway" or detail.startswith(("trunk", "primary")) else 1.6
                    if a.get("ref") in ("1", "CA 1", "101", "US 101") or a.get("shield_text") == "1": cost *= 0.8
                for part in geo():
                    line = [to_lonlat((x + px / build.EXTENT) / (1 << z), (y + py / build.EXTENT) / (1 << z)) for px, py in part]
                    # A point at least every 100 m, so side roads find something to join halfway along.
                    dense = line[:1]
                    for p, q in zip(line, line[1:]):
                        steps = max(1, math.ceil(km(p, q) / 0.1))
                        dense += [(p[0] + (q[0] - p[0]) * i / steps, p[1] + (q[1] - p[1]) * i / steps) for i in range(1, steps + 1)]
                    last = None
                    for p in dense:
                        n = node(p)
                        if last is not None and last != n:
                            d = km(nodes[last], p)
                            edges.setdefault(last, []).append((n, d * cost * factor)); edges.setdefault(n, []).append((last, d * cost * factor))
                        last = n

def pieces(edges):
    """Which connected piece each node belongs to."""
    piece = {}
    for n in edges:
        if n in piece: continue
        stack = [n]; piece[n] = n
        while stack:
            for k, _ in edges[stack.pop()]:
                if k not in piece: piece[k] = n; stack.append(k)
    return piece

def join_gaps(nodes, edges, limit):
    """Links dead ends to the nearest other line within `limit` km (station gaps, simplified data)."""
    cell = limit / 111.2; cells = {}
    key = lambda p: (int(p[0] * math.cos(math.radians(p[1])) // cell), int(p[1] // cell))
    piece = pieces(edges)
    for n, p in nodes.items(): cells.setdefault(key(p), []).append(n)
    for n in [n for n in nodes if len(edges.get(n, [])) == 1]:
        cx, cy = key(nodes[n])
        # Not its own last few points.
        near, at = {n}, n
        for _ in range(int(limit / 0.1) + 1):
            at = next((m for m, _ in edges[at] if m not in near), None)
            if at is None: break
            near.add(at)
        options = [(km(nodes[n], nodes[m]), m) for i in (-1, 0, 1) for j in (-1, 0, 1) for m in cells.get((cx + i, cy + j), []) if m not in near]
        options = sorted(o for o in options if o[0] <= limit)
        # The nearest few, and the nearest point of other pieces: the twin track is always closest.
        chosen, other = options[:4], {}
        for d, m in options:
            if piece[m] != piece[n]: other.setdefault(piece[m], (d, m))
        for d, m in chosen + sorted(other.values())[:3]:
            if d <= limit: edges[n].append((m, d * 3 + 0.02)); edges[m].append((n, d * 3 + 0.02))

def shortest(nodes, edges, start, end):
    best, back, queue = {start: 0}, {}, [(km(nodes[start], nodes[end]) * 0.8, start)]
    done = set()
    while queue:
        _, n = heapq.heappop(queue)
        if n == end: break
        if n in done: continue
        done.add(n)
        for m, c in edges.get(n, []):
            d = best[n] + c
            if d < best.get(m, 1e18): best[m] = d; back[m] = n; heapq.heappush(queue, (d + km(nodes[m], nodes[end]) * 0.8, m))
    if end not in best: return None
    path = [end]
    while path[-1] != start: path.append(back[path[-1]])
    return path[::-1]

def simplify(p, tolerance_km):
    scale = 1e6; c = math.cos(math.radians(p[0][1]))
    flat = [(x * c * scale, y * scale) for x, y in p]
    kept = build.simplified(list(flat), tolerance_km / 111.2 * scale); result, i = [], 0
    for q in kept:
        while flat[i] != q: i += 1
        result.append(p[i])
    return result

def follow(nodes, edges, line):
    """The way along the network through the rough points: (nodes used as stops, points)."""
    # Only the largest connected network, so no stop snaps to an isolated piece.
    groups = {}
    for n, g in pieces(edges).items(): groups.setdefault(g, []).append(n)
    biggest = max(groups.values(), key=len)
    stops = [min(biggest, key=lambda n: km(nodes[n], p)) for p in line]
    # Rough points that aren't near the real line would cause detours.
    stops = [s for i, (s, p) in enumerate(zip(stops, line)) if i in (0, len(line) - 1) or km(nodes[s], p) < 2.5]
    path = []
    for s, e in zip(stops, stops[1:]):
        leg = shortest(nodes, edges, s, e)
        if leg is None: return stops, []
        path += leg if not path else leg[1:]
    # Cut short detours out to a rough point and back.
    out, at = [], {}
    for n in path:
        if n in at and sum(km(nodes[p], nodes[q]) for p, q in zip(out[at[n]:], out[at[n] + 1:])) < 6:
            for m in out[at[n] + 1:]: at.pop(m, None)
            del out[at[n] + 1:]
        else:
            at[n] = len(out); out.append(n)
    return stops, [nodes[n] for n in out]

def main():
    src, dest = sys.argv[1:3]
    areas = json.load(open("Tools/street_map_areas.json"))["areas"]
    routes = {}
    for a in areas:
        if "route" not in a: continue
        mode, z = a["mode"], a["maxzoom"]
        line = [(lon, lat) for lat, lon in a["line"]]
        rough = sum(km(p, q) for p, q in zip(line, line[1:]))
        # Best data first; if the line has gaps, add the wider view's roads and join bigger gaps.
        attempts = [(0, 0.8), (0, 2), (0, 5)] if mode == "train" else [(0, 0.3), (1, 0.3), (2, 0.5), (2, 1.5)]
        for wider, limit in attempts:
            nodes, edges = {}, {}
            for step in range(wider + 1):
                area = {"name": a["name"], "line": a["line"], "km": a["km"] * 2 ** step, "minzoom": z - step, "maxzoom": z - step}
                graph(sorted(fetch.wanted([area])), src, z - step, mode, nodes, edges, 1 + step * 0.5)
            join_gaps(nodes, edges, limit)
            stops, points = follow(nodes, edges, line)
            length = sum(km(p, q) for p, q in zip(points, points[1:]))
            misses = [km(nodes[stops[0]], line[0]), km(nodes[stops[-1]], line[-1])]
            good = rough * 0.9 < length < rough * 1.6 and max(misses) < 3
            if good: break
        if good:
            points = simplify(points, 0.02 if mode == "drive" else 0.04)
            routes[a["route"]] = [[round(lat, 5), round(lon, 5)] for lon, lat in points]
        print(f"{a['route']:48} {mode:6} rough {rough:6.0f} km  traced {length:6.0f} km  {len(points) if good else 0:5} points  stops used {len(stops)}/{len(line)}  {'ok' if good else 'NOT USED'} (+{wider} wider, gaps {limit} km)  ends off by {misses[0]:.2f}, {misses[1]:.2f} km")
    with open(dest, "w") as f: json.dump({"source": "Traced along OpenStreetMap data, (c) OpenStreetMap contributors, ODbL", "routes": routes}, f, separators=(",", ":"))
    print(os.path.getsize(dest) // 1000, "KB")

if __name__ == "__main__": main()
