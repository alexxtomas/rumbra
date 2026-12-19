#!/usr/bin/env python3
"""Refresh the bundled public camera inventory. Requires Python 3.10+ and tzdata."""

import csv
import io
import json
import math
import os
import tempfile
from collections import Counter, defaultdict
from datetime import date, datetime, time, timedelta, timezone
from pathlib import Path
from urllib.parse import quote, urlparse
from urllib.request import Request, urlopen
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "Rumbra/Alerts/Spain.json"
FEED = "https://geiserx.github.io/radares-anunciados-ha/"
MADRID = "https://datos.madrid.es/"
LIGHTS = "205193-0-semaforos-foto-rojo"
OVERPASS = ["https://overpass-api.de/api/interpreter", "https://overpass.private.coffee/api/interpreter",
            "https://maps.mail.ru/osm/tools/overpass/api/interpreter"]
PAMPLONA = ("https://sig.pamplona.es/ogc/wfs?service=WFS&version=2.0.0&request=GetFeature"
            "&typeNames=SEGU_Pto_Cinemometro&outputFormat=application/json&srsName=EPSG:4326")
ZONE = ZoneInfo("Europe/Madrid")
KINDS = {"fixed": "fixed", "section": "section", "trailer": "other", "mobile_announced": "mobile",
         "mobile_recurring": "recurring", "reported": "reported"}
# Review a new publisher's reuse terms before bundling its data.
PUBLISHERS = {
    "dgt", "osm", "sct", "sct_remolc", "euskadi", "navarra", "madrid",
    "donostia", "salamanca", "murcia", "donostia_movil", "leon",
    "madrid_multas", "barcelona_multas", "osm_notes",
}


def download(url):
    with urlopen(Request(url, headers={"User-Agent": "Rumbra/1.0 (offline inventory)"}), timeout=45) as response:
        payload = response.read(16_000_001)
    if len(payload) > 16_000_000:
        raise ValueError(f"Oversize response from {url}")
    return payload


def iso_utc(value):
    return value.astimezone(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


def public_points(status, features, now, sources):
    meta = {s["source"]: s for s in status["sources"]}
    counts = Counter(f["properties"]["source"] for f in features)
    if counts != Counter({key: s["in_feed"] for key, s in meta.items()}):
        raise ValueError("Source counts changed during refresh. Retry after publication completes.")
    today = now.astimezone(ZONE).date()
    streets = defaultdict(list)
    for feature in features:
        p = feature["properties"]
        source = p["source"]
        geometry = feature["geometry"]
        kind = KINDS.get(p["kind"])
        if source not in PUBLISHERS or meta[source]["status"] != "ok":
            continue
        if not kind or p.get("active") is not True or geometry["type"] != "Point":
            continue
        start, end = p.get("valid_from"), p.get("valid_to")
        if kind == "mobile" and not (start and end):
            continue
        if (start and today < date.fromisoformat(start)) or (end and today > date.fromisoformat(end)):
            continue
        if source not in sources:
            credit = meta[source]["attribution"]
            if meta[source].get("updated"):
                credit += " · " + meta[source]["updated"]
            url = p["url"]
            if source in ("osm", "osm_notes"):
                url = "https://www.openstreetmap.org/copyright"
            elif source == "salamanca":
                url = "https://opendata.aytosalamanca.es/datosabiertos/catalogo/dataset/radares-fijos"
                credit += " · Fijos 2024-08-08"
            elif kind == "mobile":
                credit = p["attribution"] + f" · {start} – {end}"
            if urlparse(url).scheme != "https":
                raise ValueError(f"Unexpected publisher link for {source}")
            sources[source] = dict(id=source, credit=credit, url=url)

        lon, lat = geometry["coordinates"][:2]
        row = dict(id=feature["id"], lat=lat, lon=lon, kind=kind, name=p["name"], source=source)
        if end:
            until = date.fromisoformat(end) + timedelta(days=1)
            row["expires"] = iso_utc(datetime.combine(until, time.min, tzinfo=ZONE))
        if p.get("direction_semantics") == "travel" and p.get("direction_confidence") == "high":
            bearing = p.get("bearing")
            if type(bearing) in (float, int) and 0 <= bearing < 360:
                row["bearing"] = bearing
        if type(p.get("maxspeed")) is int and 0 < p["maxspeed"] <= 130:
            row["limit"] = p["maxspeed"]
        if kind == "mobile":
            row["name"] = "Zona anunciada · " + p["name"].removeprefix("Radar anunciado ")
            streets[source, start, end, row["name"]].append(row)
        else:
            yield row

    # Snap a street's centre to the nearest supplied road sample, never a new address.
    for samples in streets.values():
        lat = sum(r["lat"] for r in samples) / len(samples)
        lon = sum(r["lon"] for r in samples) / len(samples)
        scale = math.cos(math.radians(lat))
        yield min(samples, key=lambda r: ((r["lat"] - lat) ** 2 + ((r["lon"] - lon) * scale) ** 2, r["id"]))


def red_lights(sources):
    package = json.loads(download(MADRID + "api/3/action/package_show?id=" + LIGHTS))["result"]
    if package["license_id"] != "cc-by" or "/by/4.0/" not in package["license_url"]:
        raise ValueError("Review updated Madrid licence first")
    csv_url = next(r["url"] for r in package["resources"] if r["format"] == "CSV")
    if not csv_url.startswith(MADRID + "dataset/" + LIGHTS + "/"):
        raise ValueError("Unexpected Madrid CSV resource")
    data = download(csv_url)
    try:
        text = data.decode("utf-8-sig")
    except UnicodeDecodeError:
        text = data.decode("cp1252")
    source = "madrid_foto_rojo"
    credit = "Origen de los datos: Ayuntamiento de Madrid (CC BY 4.0) · Foto-rojo · " + package["modified"][:10]
    sources[source] = dict(id=source, credit=credit, url=MADRID + "dataset/" + LIGHTS)
    for record in csv.DictReader(io.StringIO(text), delimiter=";"):
        if record["activo"] == "1":
            yield dict(id="madrid-light-" + record["id"], lat=float(record["latitud"]),
                       lon=float(record["longitud"]), kind="light", name="Foto-rojo · " + record["nombre"],
                       source=source)


def near(points, lat, lon, metres=60):
    scale = math.cos(math.radians(lat))
    limit = (metres / 111_195) ** 2
    return any((p["lat"] - lat) ** 2 + ((p["lon"] - lon) * scale) ** 2 < limit for p in points)


def red_light_relations(sources, existing):
    """Cameras in OpenStreetMap red-light enforcement relations that are not speed camera nodes."""
    query = ('[out:json][timeout:120];area["ISO3166-1"="ES"][admin_level=2]->.es;'
             'rel(area.es)["type"="enforcement"]["enforcement"~"^(traffic_signals|red_light_camera)$"];'
             'out body;>;out skel qt;')
    for server in OVERPASS:
        request = Request(server, data=("data=" + quote(query)).encode(),
                          headers={"User-Agent": "Rumbra/1.0 (offline inventory)"})
        try:
            with urlopen(request, timeout=180) as response:
                elements = json.loads(response.read(16_000_001))["elements"]
            break
        except (OSError, ValueError) as error:
            print("Overpass unavailable:", server, error)
    else:
        raise ValueError("No Overpass server answered")
    nodes = {e["id"]: e for e in elements if e["type"] == "node"}
    found = []
    for relation in (e for e in elements if e["type"] == "relation"):
        for member in relation["members"]:
            node = nodes.get(member["ref"]) if member["type"] == "node" and member["role"] == "device" else None
            if not node or near(existing + found, node["lat"], node["lon"]):
                continue
            found.append(dict(id=f"osm-light-{node['id']}", lat=node["lat"], lon=node["lon"], kind="light",
                              name="Semáforo con cámara (OSM)", source="osm"))
    if found:
        sources.setdefault("osm", dict(id="osm", credit="© OpenStreetMap contributors (ODbL 1.0)",
                                       url="https://www.openstreetmap.org/copyright"))
    return found


def pamplona(sources, existing):
    """Pamplona's municipal speed cameras, CC BY 4.0."""
    found = []
    for feature in json.loads(download(PAMPLONA))["features"]:
        lon, lat = feature["geometry"]["coordinates"][:2]
        if near(existing + found, lat, lon):
            continue
        place = (feature["properties"].get("UBICACION") or "").strip()
        found.append(dict(id=f"pamplona-{feature['properties']['ID_N']}", lat=lat, lon=lon, kind="fixed",
                          name="Radar municipal · " + (place or "Pamplona"), source="pamplona"))
    if found:
        sources["pamplona"] = dict(id="pamplona", credit="Ayuntamiento de Pamplona / Iruñeko Udala (CC BY 4.0)",
                                   url="https://datos.gob.es/es/catalogo/a15002917-control-de-trafico-cinemometros-ayuntamiento-de-pamplona-iruneko-udala1")
    return found


def geometry(status, features, cameras, sources):
    meta = status["roads"]
    if meta["status"] != "ok" or meta["generated"] != status["generated"]:
        raise ValueError("Road metadata is out of sync")
    raw = download(FEED + "roads.json")
    roads = json.loads(raw)
    if len(raw) != meta["bytes"] or roads["version"] != 1 or roads["precision"] != 5:
        raise ValueError("Incompatible or mismatched road snapshot")
    lines = roads["features"]
    approaches = {}
    for camera in cameras:
        choices = lines.get(camera["id"], {}).get("approaches", [])
        if len(choices) == 1:
            approaches[camera["id"]] = choices[0]["polyline"]

    stretches = {}
    invive = next(s for s in status["sources"] if s["source"] == "dgt_invive")
    if invive["status"] == "ok":
        for feature in features:
            p = feature["properties"]
            if p["source"] != "dgt_invive" or p.get("active") is not True:
                continue
            line = lines.get(feature["id"], {}).get("line")
            if p["kind"] == "stretch" and p.get("direction") == "both" and line:
                stretches[feature["id"]] = dict(name=p["name"], line=line)
    if stretches:
        sources["dgt_invive"] = dict(id="dgt_invive", credit=invive["attribution"],
                                    url="https://nap.dgt.es/es/dataset/tramos-invive")
    if not approaches:
        raise ValueError("Missing approach geometry")
    return approaches, stretches


def save(name, value):
    path = OUTPUT.parent / name
    body = json.dumps(value, ensure_ascii=False, allow_nan=False, separators=(",", ":"))
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False, encoding="utf-8") as tmp:
        tmp.write(body + "\n")
    os.chmod(tmp.name, 0o644)
    os.replace(tmp.name, path)


def main():
    status = json.loads(download(FEED + "status.json"))
    generated = datetime.fromisoformat(status["generated"].replace("Z", "+00:00"))
    now = datetime.now(timezone.utc)
    if not -timedelta(minutes=10) <= now - generated <= timedelta(hours=36):
        raise ValueError("Upstream snapshot out of date or local clock incorrect")
    feed = json.loads(download(FEED + "feed.geojson"))
    if feed["type"] != "FeatureCollection" or len(feed["features"]) != status["features"]:
        raise ValueError("Mismatched feed and status snapshots")
    sources = {}
    points = list(public_points(status, feed["features"], now, sources))
    points.extend(red_lights(sources))
    points.extend(red_light_relations(sources, points))
    points.extend(pamplona(sources, points))

    ids = set()
    unique = {}
    for p in points:
        if not (27 <= p["lat"] <= 44 and -19 <= p["lon"] <= 5):
            raise ValueError(f"Coordinates outside Spain's bounding box for {p['id']}")
        if not p["name"].strip() or not p["id"] or p["id"] in ids:
            raise ValueError(f"Invalid record or duplicate ID {p['id']}")
        ids.add(p["id"])
        # Preserve colocated devices that serve different approaches or have different limits.
        key = (p["kind"], p["lat"], p["lon"], p.get("bearing"), p.get("limit"), p.get("expires"))
        unique.setdefault(key, p)
    cameras = sorted(unique.values(), key=lambda p: p["id"])
    by_kind = Counter(r["kind"] for r in cameras)
    if by_kind["fixed"] < 1000 or not by_kind["light"] or not by_kind["section"]:
        raise ValueError("Incomplete inventory, preserving previous bundle")
    approaches, stretches = geometry(status, feed["features"], cameras, sources)
    inventory = dict(generated=iso_utc(generated), cameras=cameras, sources=[sources[k] for k in sorted(sources)])
    save("Roads.json", approaches)
    save("Stretches.json", stretches)
    save(OUTPUT.name, inventory)
    print("Single approaches:", len(approaches), "Bidirectional stretches:", len(stretches))
    print(inventory["generated"], len(cameras), dict(by_kind))
    print("Source status exceptions:", {s["source"]: s["status"] for s in status["sources"] if s["status"] != "ok"})


if __name__ == "__main__":
    main()
