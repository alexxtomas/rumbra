# Europe support

Rumbra started as a Spain-only app. This page was the plan and is still the shared contract for its support of simpler European countries. Russia and similar markets are out of scope.

## Scope

| Code | Country | Alert policy | Units |
| --- | --- | --- | --- |
| ES | Spain | full | metric |
| PT | Portugal | full | metric |
| FR | France | zones | metric |
| IT | Italy | zones | metric |
| AD | Andorra | full | metric |
| BE | Belgium | full | metric |
| NL | Netherlands | full | metric |
| LU | Luxembourg | full | metric |
| DE | Germany | off | metric |
| AT | Austria | full | metric |
| CH | Switzerland | off | metric |
| IE | Ireland | off | metric |
| GB | United Kingdom | full | imperial (miles, mph) |

Languages for the interface and the voice: English, Spanish, Portuguese, French, Italian, German and Dutch.

The comparison already works in all of them: MapKit, Waze's live map (`geo_env=row` covers Europe), the Google Maps website and HERE are European services, and Radarbot exists in every country above.

## Contract 1: country data files

Spain keeps its bundled `Rumbra/Alerts/Spain.json`. Every other country gets a file built from OpenStreetMap by `scripts/import_europe.py` and published by a GitHub Actions workflow as assets of the GitHub release tagged `europe-data`:

```
https://github.com/alexxtomas/rumbra/releases/download/europe-data/manifest.json
https://github.com/alexxtomas/rumbra/releases/download/europe-data/<CODE>.json
```

`<CODE>.json` has the same shape as `Spain.json`, so `CameraIndex` decodes it unchanged, plus a `country` field:

```json
{
  "generated": "2026-12-19T03:00:00Z",
  "country": "FR",
  "cameras": [
    {"id": "osm-node-123", "lat": 48.85, "lon": 2.35, "kind": "fixed", "name": "Speed camera A6 · 110", "source": "osm", "limit": 110, "bearing": 182.0}
  ],
  "sources": [{"id": "osm", "credit": "© OpenStreetMap contributors (ODbL 1.0)", "url": "https://www.openstreetmap.org/copyright"}]
}
```

- `kind` is one of the existing `Camera.Kind` raw values: `fixed`, `section`, `light` and, only if the data really says so, `mobile` or `other`. Never invent new kinds.
- `bearing` is the travel direction of the monitored traffic in degrees, the same meaning as in `Spain.json`. Omit it unless the OSM data gives it with confidence.
- `limit` is an integer in the country's sign units (km/h, or mph in GB), omitted when unknown.
- `expires` is not used for OSM data.

`manifest.json`:

```json
{"generated": "2026-12-19T03:00:00Z", "countries": [{"country": "FR", "file": "FR.json", "cameras": 3412, "bytes": 512345, "sha256": "…"}]}
```

## Contract 2: countries and alert policy

`Rumbra/Alerts/Countries.swift` defines `Country` (ISO codes above), `Country.containing(_:)` and `Country.policy`, an `AlertPolicy`:

- `full`: camera type, distance and position.
- `zones`: only a generic danger-zone warning, never the camera type or exact position. France allows only this.
- `off`: no camera alerts while driving. Switzerland bans warning apps; in Germany the driver may not use them.

The policies above were checked against each country's law, with sources, in [countries.md](countries.md). Where the law was unclear (Italy, Ireland) Rumbra takes the stricter reading.

## Work split

Each workstream owns its files. Touch another workstream's files only where the brief says so, and keep those edits small.

| Workstream | Owns |
| --- | --- |
| A. Data pipeline | `scripts/import_europe.py`, `.github/workflows/europe-data.yml`, the Europe sections of `docs/data.md` and `LICENSE-DATA.md` |
| B. Countries in the app | `Countries.swift` (borders and verified policies), new `Rumbra/Alerts/CountryData.swift`, index loading in `CameraIndex.swift` and `DriveSession.swift` (`init` and a reload), `AlertsView.swift`, the alerts label in `Planner.swift`, `docs/countries.md` |
| C. Units and voice | units in `Journal.swift`, `HistoryView.swift` and `Planner.swift`, `Kind.spoken` and `Voice` in `CameraIndex.swift`, the alert logic in `DriveSession.accept`, Google distances in `WebRoutes.swift`, the voice row of `AlertsView.swift` |
| D. Companions | `scripts/shortcuts.py`, `Navigator` in `DriveSession.swift`, `RouteSettings` in `GoogleRoutes.swift`, `docs/compare.md` |
| E. Translations (after A to D) | `*.lproj`, `knownRegions` in `project.pbxproj` |
