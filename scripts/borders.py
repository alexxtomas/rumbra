#!/usr/bin/env python3
"""Builds Rumbra/Alerts/Borders.json, the offline country borders, from Natural Earth.

Natural Earth 1:10m admin-0 countries is public domain. Only the supported countries are kept,
overseas parts outside Europe are dropped, rings are simplified with Douglas-Peucker and stored as
encoded polylines (five decimals, latitude then longitude). Standard library only.

    python3 scripts/borders.py [--tolerance 0.001]
"""

import argparse
import hashlib
import json
import math
import pathlib
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = ("https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/"
          "geojson/ne_10m_admin_0_countries.geojson")
CACHE = ROOT / ".artifacts" / "borders" / "ne_10m_admin_0_countries.geojson"
OUTPUT = ROOT / "Rumbra" / "Alerts" / "Borders.json"
COUNTRIES = {"ESP": "ES", "PRT": "PT", "FRA": "FR", "ITA": "IT", "AND": "AD", "BEL": "BE", "NLD": "NL",
             "LUX": "LU", "DEU": "DE", "AUT": "AT", "CHE": "CH", "IRL": "IE", "GBR": "GB"}
# Europe with the Canaries, Madeira and the Azores; drops French and Dutch overseas territories.
EUROPE = (27.0, 72.0, -32.0, 45.0)


def download():
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(SOURCE, timeout=120) as response:
            CACHE.write_bytes(response.read())
    data = CACHE.read_bytes()
    print(f"source {SOURCE}\nsha256 {hashlib.sha256(data).hexdigest()}")
    return json.loads(data)


def simplify(points, tolerance):
    """Douglas-Peucker on an open ring of (lat, lon), longitude scaled to local metres."""
    if len(points) < 4:
        return points
    scale = math.cos(math.radians(sum(p[0] for p in points) / len(points)))

    def distance(p, a, b):
        px, py, ax, ay, bx, by = p[1] * scale, p[0], a[1] * scale, a[0], b[1] * scale, b[0]
        dx, dy = bx - ax, by - ay
        if dx == 0 and dy == 0:
            return math.hypot(px - ax, py - ay)
        t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)))
        return math.hypot(px - ax - t * dx, py - ay - t * dy)

    # Split the ring at its farthest point from the start so both halves have distinct ends.
    far = max(range(len(points)), key=lambda i: distance(points[i], points[0], points[0]))
    keep = {0, far, len(points) - 1}
    stack = [(0, far), (far, len(points) - 1)]
    while stack:
        first, last = stack.pop()
        best, index = 0, None
        for i in range(first + 1, last):
            d = distance(points[i], points[first], points[last])
            if d > best:
                best, index = d, i
        if index is not None and best > tolerance:
            keep.add(index)
            stack += [(first, index), (index, last)]
    return [points[i] for i in sorted(keep)]


def encode(points):
    def number(value):
        value = ~(value << 1) if value < 0 else value << 1
        chunks = ""
        while value >= 0x20:
            chunks += chr((0x20 | (value & 0x1F)) + 63)
            value >>= 5
        return chunks + chr(value + 63)

    result, last = "", (0, 0)
    for lat, lon in points:
        current = (round(lat * 1e5), round(lon * 1e5))
        result += number(current[0] - last[0]) + number(current[1] - last[1])
        last = current
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--tolerance", type=float, default=0.001, help="degrees, about 100 m")
    args = parser.parse_args()
    borders, total = {}, 0
    for feature in download()["features"]:
        code = COUNTRIES.get(feature["properties"]["ADM0_A3"])
        if not code:
            continue
        geometry = feature["geometry"]
        polygons = geometry["coordinates"] if geometry["type"] == "MultiPolygon" else [geometry["coordinates"]]
        rings = []
        for polygon in polygons:
            for ring in polygon:
                points = [(lat, lon) for lon, lat in ring]
                if points[0] == points[-1]:
                    points.pop()
                lats, lons = [p[0] for p in points], [p[1] for p in points]
                if max(lats) < EUROPE[0] or min(lats) > EUROPE[1] or max(lons) < EUROPE[2] or min(lons) > EUROPE[3]:
                    continue
                simple = []
                for point in simplify(points, args.tolerance):
                    rounded = (round(point[0], 5), round(point[1], 5))
                    if not simple or simple[-1] != rounded:
                        simple.append(rounded)
                if len(simple) >= 3:
                    rings.append(encode(simple))
                    total += len(simple)
        borders[code] = rings
    missing = set(COUNTRIES.values()) - borders.keys()
    if missing:
        raise SystemExit(f"missing countries: {sorted(missing)}")
    document = {"source": "Natural Earth 1:10m admin-0 countries 5.1.2, public domain",
                "tolerance": args.tolerance, "countries": dict(sorted(borders.items()))}
    OUTPUT.write_text(json.dumps(document, separators=(",", ":")) + "\n")
    print(f"{OUTPUT.relative_to(ROOT)}: {len(borders)} countries, "
          f"{sum(map(len, borders.values()))} rings, {total} points, {OUTPUT.stat().st_size} bytes")


if __name__ == "__main__":
    main()
