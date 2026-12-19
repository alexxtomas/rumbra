#!/usr/bin/env python3
"""Build per-country camera files from OpenStreetMap for the europe-data release. Python 3.10+.

Writes <CODE>.json in the shape of Rumbra/Alerts/Spain.json plus a country field, and manifest.json
describing every country file in the output folder. See docs/europe.md and docs/data.md.
"""

import argparse
import hashlib
import http.client
import json
import math
import os
import re
import sys
import tempfile
import time
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import quote
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
OVERPASS = ["https://overpass-api.de/api/interpreter", "https://overpass.openstreetmap.fr/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter", "https://overpass.private.coffee/api/interpreter"]
AGENT = "Rumbra camera importer (github.com/alexxtomas/rumbra)"
TIMEOUT = 600  # seconds Overpass may spend on one country
SILENCE = 300  # seconds without a byte before trying the next server
ROUNDS = 4
MAX_BYTES = 200_000_000
SOURCE = dict(id="osm", credit="© OpenStreetMap contributors (ODbL 1.0)", url="https://www.openstreetmap.org/copyright")
# European territory as (south, west, north, east), islands included and overseas regions left out, and the
# least number of cameras a healthy build has: about half of the first import, 19 December 2026.
COUNTRIES = {
    "PT": ((32.2, -31.6, 42.2, -6.1), 150),
    "FR": ((41.3, -5.3, 51.2, 9.7), 2000),
    "IT": ((35.4, 6.6, 47.1, 18.6), 2700),
    "AD": ((42.42, 1.40, 42.66, 1.79), 15),
    "BE": ((49.49, 2.54, 51.51, 6.41), 800),
    "NL": ((50.75, 3.30, 53.70, 7.23), 300),
    "LU": ((49.44, 5.73, 50.19, 6.53), 20),
    "DE": ((47.27, 5.86, 55.10, 15.05), 2500),
    "AT": ((46.37, 9.53, 49.02, 17.17), 700),
    "CH": ((45.81, 5.95, 47.81, 10.50), 300),
    "IE": ((51.40, -10.70, 55.40, -5.90), 9),
    "GB": ((49.85, -8.70, 60.90, 1.80), 1600),
}
KINDS = {"fixed", "section", "light", "mobile", "other"}
LABELS = {"fixed": "Speed camera", "section": "Average speed", "light": "Red light camera"}
# Checked in order, so a camera that also does red lights counts as a speed camera. SPECS is a British
# average-speed system; mobile cameras have no dates in OSM, and Spain's importer drops undated ones too.
ENFORCEMENT = [("section", {"average_speed", "average", "specs", "section_control"}),
               ("fixed", {"maxspeed", "speed_camera"}),
               ("light", {"traffic_signals", "red_light", "red_light_camera"}),
               ("skip", {"mobile", "access", "maxheight", "maxweight", "mindistance", "check", "informational"})]
NOT_DRIVABLE = {"footway", "cycleway", "path", "pedestrian", "steps", "track", "bridleway", "corridor",
                "platform", "construction", "proposed", "abandoned", "razed", "elevator", "busway", "bus_guideway"}
SPAN = (20, 1000)  # metres from a relation's from to its end that give a trusted travel bearing
AGREE = 30  # degrees: bearings this close describe one direction
SECTION_END = 150  # metres: a section's camera this close to its from or to node is that end
TWIN = 50  # metres: same-kind points this close that agree on bearing and limit are one camera


def query(code):
    """Speed camera nodes, enforcement relations with their member nodes, the roads through both and the
    ids of the nodes inside the country."""
    return (f'[out:json][timeout:{TIMEOUT}];area["ISO3166-1"="{code}"][admin_level=2]->.a;'
            'node(area.a)["highway"="speed_camera"]->.c;'
            'rel(area.a)["type"="enforcement"]["enforcement"~"maxspeed|average|traffic_signals|red_light"]->.r;'
            'node(r.r)->.m;(.c;node.m(area.a););convert inside ::id=id();out;'
            '(way(bn.c);way(bn.m);)->.w;way.w["highway"]->.w;'
            '(.c;.m;);out body qt;.r out body qt;.w out body qt;')


def fetch(code):
    body = ("data=" + quote(query(code))).encode()
    for attempt in range(ROUNDS):
        if attempt:
            time.sleep(30 * 2 ** (attempt - 1))
        for server in list(OVERPASS):
            try:
                request = Request(server, data=body, headers={"User-Agent": AGENT})
                with urlopen(request, timeout=SILENCE) as response:
                    raw = response.read(MAX_BYTES + 1)
                if len(raw) > MAX_BYTES:
                    raise ValueError("oversize response")
                payload = json.loads(raw)
                remark = payload.get("remark") or ""
                if "error" in remark.lower():
                    raise ValueError(remark)
                stamp = datetime.fromisoformat(payload["osm3s"]["timestamp_osm_base"].replace("Z", "+00:00"))
                if datetime.now(timezone.utc) - stamp > timedelta(days=2):
                    raise ValueError(f"stale database from {stamp}")
                OVERPASS.insert(0, OVERPASS.pop(OVERPASS.index(server)))  # ask it first for the next country
                return payload, stamp
            except (OSError, ValueError, KeyError, http.client.HTTPException) as error:
                print(f"{code}: {server}: {error}", file=sys.stderr, flush=True)
    raise RuntimeError("no Overpass server answered")


def metres(a, b):
    scale = math.cos(math.radians((a["lat"] + b["lat"]) / 2))
    return math.hypot(a["lat"] - b["lat"], (a["lon"] - b["lon"]) * scale) * 111_195


def heading(a, b):
    lat1, lat2 = math.radians(a["lat"]), math.radians(b["lat"])
    delta = math.radians(b["lon"] - a["lon"])
    y = math.sin(delta) * math.cos(lat2)
    x = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(delta)
    return math.degrees(math.atan2(y, x)) % 360


def gap(a, b):
    return abs((a - b + 540) % 360 - 180)


def agreed(bearings):
    """The mean of bearings that all point one way, else None."""
    if not bearings or any(gap(a, b) > AGREE for a in bearings for b in bearings):
        return None
    x = sum(math.cos(math.radians(b)) for b in bearings)
    y = sum(math.sin(math.radians(b)) for b in bearings)
    return round(math.degrees(math.atan2(y, x))) % 360


def limit(value, code):
    """An OSM maxspeed as an integer in sign units: mph in GB, km/h elsewhere. None when not one plain value."""
    match = re.fullmatch(r"\s*(\d{1,3})\s*(km/h|kmh|kph|mph)?\s*", value or "")
    if not match:
        return None
    speed, unit = int(match[1]), match[2] or "km/h"
    if code == "GB":
        return speed if unit == "mph" and 5 <= speed <= 70 else None
    return speed if unit != "mph" and 5 <= speed <= 130 else None


def enforcement(value):
    """The kind an enforcement, speed_camera or maxspeed:enforcement value names: "skip" for cameras that
    enforce something else or move, None when it names nothing known."""
    values = {re.sub(r"[\s-]+", "_", v.strip(" =").lower()) for v in re.split(r"[;,]", value or "")}
    for kind, names in ENFORCEMENT:
        if values & names:
            return kind
    return None


def retired(tags):
    return ("yes" in (tags.get("disused"), tags.get("abandoned"), tags.get("dummy"), tags.get("construction"))
            or tags.get("operational_status", "operational") != "operational")


def build(code, payload):
    elements = {}
    for e in payload["elements"]:
        elements.setdefault((e["type"], e["id"]), {}).update(e)
    inside = {i for t, i in elements if t == "inside"}
    nodes = {i: e for (t, i), e in elements.items() if t == "node"}
    relations = [e for (t, i), e in sorted(elements.items()) if t == "relation"]
    ways_of = defaultdict(list)
    for (kind, _), way in sorted(elements.items()):
        if kind == "way" and way.get("tags", {}).get("highway") not in NOT_DRIVABLE:
            for node in way.get("nodes", []):
                ways_of[node].append(way)
    skipped = Counter()

    def road(*node_ids):
        refs = Counter(w["tags"]["ref"].split(";")[0].strip() for n in node_ids for w in ways_of.get(n, ())
                       if w["tags"].get("ref"))
        return min(refs, key=lambda r: (-refs[r], r)) if refs else None

    # Each relation device collects what its relations say: kind, limit, travel bearing, road nodes.
    devices = defaultdict(list)
    ends = set()
    rows = []
    for rel in relations:
        kind = enforcement(rel.get("tags", {}).get("enforcement"))
        if kind in (None, "skip"):
            continue
        roles = defaultdict(list)
        for member in rel.get("members", []):
            if member["type"] == "node" and member["ref"] in nodes:
                roles[member["role"]].append(nodes[member["ref"]])
            elif member["role"] == "device":
                skipped["device not a node"] += 1
        cameras = []
        for node in roles["device"]:
            highway = node.get("tags", {}).get("highway")
            if retired(node.get("tags", {})):
                skipped["retired"] += 1
            elif highway in (None, "speed_camera") or (kind == "light" and highway == "traffic_signals"):
                cameras.append(node)
            else:
                skipped[f"device tagged highway={highway}"] += 1
        speed = limit(rel["tags"].get("maxspeed"), code)
        starts, stops = roles["from"], roles["to"]
        if kind == "section":
            last = stops[0] if len(stops) == 1 else cameras[0] if not stops and len(cameras) == 1 else None
            if len(starts) != 1 or last is None:
                skipped["section without one from and one to"] += 1
            else:
                marks = []
                for end in (starts[0], last):
                    near = [c for c in cameras if metres(c, end) <= SECTION_END]
                    marks.append(min(near, key=lambda c: (metres(c, end), c["id"])) if near else end)
                if metres(*marks) < TWIN:
                    marks = [starts[0], last]
                if metres(*marks) < TWIN:
                    skipped["section shorter than 50 m"] += 1
                else:
                    ends.update(c["id"] for c in cameras if min(metres(c, starts[0]), metres(c, last)) <= SECTION_END)
                    for which, mark in zip(("from", "to"), marks):
                        if mark["id"] in inside:
                            rows.append(dict(id=f"osm-relation-{rel['id']}-{which}", lat=mark["lat"],
                                             lon=mark["lon"], kind="section", limit=speed, bearing=None,
                                             road=road(starts[0]["id"], last["id"])))
        for camera in cameras:
            bearing = None
            if kind != "section" and len(starts) == 1 and len(stops) <= 1:
                end = stops[0] if stops else camera
                if SPAN[0] <= metres(starts[0], end) <= SPAN[1]:
                    bearing = heading(starts[0], end)
            approach = [n["id"] for n in starts + stops]
            devices[camera["id"]].append((kind, speed, bearing, approach))

    tagged = {i for i, n in nodes.items() if n.get("tags", {}).get("highway") == "speed_camera"}
    for node_id in sorted((tagged | set(devices)) - ends):
        if node_id not in inside:
            continue
        node = nodes[node_id]
        tags = node.get("tags", {})
        said = devices.get(node_id, [])
        kinds = {k for k, *_ in said}
        if said:
            kind = next(k for k in ("fixed", "light", "section") if k in kinds)
        else:
            named = {enforcement(tags.get(k)) for k in ("enforcement", "speed_camera", "maxspeed:enforcement")}
            kind = next((k for k in ("section", "fixed", "light") if k in named), "skip" if "skip" in named else "fixed")
        if kind == "skip" or retired(tags) or tags.get("mobile") == "yes":
            skipped["not a working fixed camera"] += 1
            continue
        speed = limit(tags.get("maxspeed"), code)
        if speed is None:
            speeds = {s for _, s, _, _ in said if s is not None}
            speed = speeds.pop() if len(speeds) == 1 else None
        # A relation without a bearing may watch the other direction, so every relation must give one.
        bearings = [b for _, _, b, _ in said]
        bearing = None if None in bearings else agreed(bearings)
        if node_id in ways_of:
            where = road(node_id)
        else:
            where = road(*(n for *_, approach in said for n in approach))
        rows.append(dict(id=f"osm-node-{node_id}", lat=node["lat"], lon=node["lon"], kind=kind, limit=speed,
                         bearing=bearing, road=where))
    return rows, skipped


def dedupe(rows):
    """Merge same-kind points within TWIN metres that agree on bearing and limit: node and relation
    mapping of one camera, or one camera mapped twice. Points that disagree stay, since nearby cameras
    can watch opposite directions."""
    def twins(a, b):
        if a["kind"] != b["kind"] or metres(a, b) > TWIN:
            return False
        if (a["bearing"] is None) != (b["bearing"] is None):
            return False
        if a["bearing"] is not None and gap(a["bearing"], b["bearing"]) > AGREE:
            return False
        return a["limit"] is None or b["limit"] is None or a["limit"] == b["limit"]

    grid = defaultdict(list)
    kept = []
    merged = 0
    order = sorted(rows, key=lambda r: (r["limit"] is None, not r["id"].startswith("osm-relation"),
                                        int(re.search(r"\d+", r["id"])[0]), r["id"]))
    for row in order:
        cell = (math.floor(row["lat"] / 0.001), math.floor(row["lon"] / 0.0015))
        near = (k for dy in (-1, 0, 1) for dx in (-1, 0, 1) for k in grid[cell[0] + dy, cell[1] + dx])
        twin = next((k for k in near if twins(k, row)), None)
        if twin:
            merged += 1
            twin["limit"] = twin["limit"] or row["limit"]
            twin["road"] = twin["road"] or row["road"]
        else:
            kept.append(row)
            grid[cell].append(row)
    return kept, merged


def finish(row):
    name = LABELS[row["kind"]]
    if row["road"] and len(row["road"]) <= 12 and not row["road"].isdigit():  # Swiss roads are bare numbers
        name += " " + row["road"]
    if row["limit"]:
        name += f" · {row['limit']}"
    out = dict(id=row["id"], lat=round(row["lat"], 7), lon=round(row["lon"], 7), kind=row["kind"], name=name,
               source="osm")
    if row["limit"]:
        out["limit"] = row["limit"]
    if row["bearing"] is not None:
        out["bearing"] = row["bearing"]
    return out


def validate(code, cameras, outside):
    (south, west, north, east), minimum = COUNTRIES[code]
    if outside > max(10, len(cameras) // 4):
        raise ValueError(f"{outside} points outside the bounding box, check the area")
    if len(cameras) < minimum:
        raise ValueError(f"{len(cameras)} cameras, fewer than {minimum}")
    if len({c["id"] for c in cameras}) != len(cameras):
        raise ValueError("duplicate ids")
    for c in cameras:
        if not (south <= c["lat"] <= north and west <= c["lon"] <= east):
            raise ValueError(f"{c['id']} outside the bounding box")
        if c["kind"] not in KINDS or not c["name"].strip():
            raise ValueError(f"{c['id']} has an invalid kind or name")
        if "limit" in c and not (type(c["limit"]) is int and c["limit"] > 0):
            raise ValueError(f"{c['id']} has an invalid limit")
        if "bearing" in c and not (type(c["bearing"]) is int and 0 <= c["bearing"] < 360):
            raise ValueError(f"{c['id']} has an invalid bearing")


def save(path, value):
    body = json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":")) + "\n"
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False, encoding="utf-8") as tmp:
        tmp.write(body)
    os.chmod(tmp.name, 0o644)
    os.replace(tmp.name, path)


def iso_utc(value):
    return value.astimezone(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def country(code, out):
    payload, stamp = fetch(code)
    rows, skipped = build(code, payload)
    (south, west, north, east), _ = COUNTRIES[code]
    inside = [r for r in rows if south <= r["lat"] <= north and west <= r["lon"] <= east]
    outside = len(rows) - len(inside)
    rows, merged = dedupe(inside)
    cameras = sorted((finish(r) for r in rows), key=lambda c: c["id"])
    validate(code, cameras, outside)
    save(out / f"{code}.json", dict(generated=iso_utc(stamp), country=code, cameras=cameras, sources=[SOURCE]))
    kinds = Counter(c["kind"] for c in cameras)
    print(f"{code}: {len(cameras)} cameras {dict(sorted(kinds.items()))}, "
          f"{sum('limit' in c for c in cameras)} with limit, {sum('bearing' in c for c in cameras)} with bearing, "
          f"{merged} merged, {outside} outside the box, OSM {iso_utc(stamp)}", flush=True)
    if skipped:
        print(f"{code}: skipped {dict(skipped)}", flush=True)


def manifest(out):
    """Describe every valid country file in the folder, including ones kept from an earlier build."""
    entries = []
    for code in sorted(COUNTRIES):
        path = out / f"{code}.json"
        if not path.exists():
            continue
        raw = path.read_bytes()
        try:
            data = json.loads(raw)
        except ValueError:
            data = None
        if not (isinstance(data, dict) and data.get("country") == code and isinstance(data.get("cameras"), list)):
            print(f"{code}: ignoring unreadable {path.name}", file=sys.stderr)
            continue
        entries.append(dict(country=code, file=path.name, cameras=len(data["cameras"]), bytes=len(raw),
                            sha256=hashlib.sha256(raw).hexdigest()))
    save(out / "manifest.json", dict(generated=iso_utc(datetime.now(timezone.utc)), countries=entries))
    return entries


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--countries", default=",".join(COUNTRIES),
                        help="comma-separated ISO codes, default: " + ",".join(COUNTRIES))
    parser.add_argument("--out", type=Path, default=ROOT / ".artifacts/europe")
    args = parser.parse_args()
    codes = [c.strip().upper() for c in args.countries.split(",") if c.strip()]
    unknown = [c for c in codes if c not in COUNTRIES]
    if unknown:
        parser.error(f"unsupported countries: {', '.join(unknown)} (Spain ships with the app)")
    args.out.mkdir(parents=True, exist_ok=True)
    failed = []
    for i, code in enumerate(codes):
        if i:
            time.sleep(10)
        try:
            country(code, args.out)
        except (RuntimeError, ValueError, KeyError) as error:
            print(f"{code}: FAILED, keeping any previous file: {error}", file=sys.stderr, flush=True)
            failed.append(code)
    entries = manifest(args.out)
    print("manifest:", ", ".join(f"{e['country']} {e['cameras']}" for e in entries))
    if failed:
        print("failed:", ",".join(failed), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
