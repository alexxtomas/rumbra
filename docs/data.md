# Offline road inventory

Run `python3 scripts/import_cameras.py` from the repository root with Python 3.10+ and the system time zone database. This downloads public data, filters it, then replaces three JSON resources in `Rumbra/Alerts`. Rebuild the app to ship the new snapshot. The script makes no requests containing trip history or personal coordinates.

## What the importer reads

- [Radares Anunciados](https://geiserx.github.io/radares-anunciados-ha/) publishes a [GeoJSON feed](https://geiserx.github.io/radares-anunciados-ha/feed.geojson), [road geometry](https://geiserx.github.io/radares-anunciados-ha/roads.json) and [status report](https://geiserx.github.io/radares-anunciados-ha/status.json). The [catalogue](https://datos.gob.es/ca/aplicaciones/radares-anunciados) describes its sources. A recent build can include older public inventories. In particular, the DGT file reported a publication date of 18 December 2025 in the 14 December 2026 snapshot.
- [OpenStreetMap red-light enforcement relations](https://wiki.openstreetmap.org/wiki/ES:Relation:enforcement) through the Overpass API, with two mirrors as fallback. Camera nodes in `enforcement=traffic_signals` or `red_light_camera` relations that lie more than 60 m from every other point become red-light records.
- [Pamplona's speed cameras](https://datos.gob.es/es/catalogo/a15002917-control-de-trafico-cinemometros-ayuntamiento-de-pamplona-iruneko-udala1) through the city WFS, CC BY 4.0, under the same 60 m rule.
- [Madrid's red-light dataset](https://datos.madrid.es/dataset/205193-0-semaforos-foto-rojo) supplies additional active sites. The importer looks up the current CSV through CKAN, reads WGS84 coordinates and keeps rows marked active. In the first import, metadata changed on 22 October 2026 and described coverage through 9 December 2025. The city labels updates as annual.

Refresh before distributing each build. The script checks source counts, geometry version and byte length, publication timestamps, identifiers, bounds and minimum coverage before writing. It refuses to refresh from a snapshot older than 36 hours, ignores publishers marked stale or missing and prints status exceptions. Review source dates, counts and licence changes on every refresh. A successful download does not guarantee completeness.

## Interpretation

The 17 December 2026 13:27 UTC feed contained 4,744 features. The app snapshot includes 2,913 point records after adding Madrid's red-light file, 64 OpenStreetMap red-light cameras and 6 Pamplona cameras.

| Category | Point records | Meaning |
|---|---:|---|
| Fixed | 2,280 | A published camera location or mapped housing |
| Section | 393 | An average-speed section marker, possibly one of several per section |
| Red light | 101 | Madrid municipal record or OpenStreetMap enforcement camera |
| Trailer | 53 | Published potential trailer sites in Catalonia |
| Mapper reports | 35 | Open OpenStreetMap notes reporting a camera, unconfirmed |
| Frequent mobile | 33 | Madrid and Barcelona streets with repeated speed fines, from municipal fine data |
| Announced mobile | 18 | One representative road sample per published street and validity period |

The input already combines multiple publishers. The importer removes exact duplicates by type, coordinates, bearing, limit and expiry. It keeps nearby sites separate because parallel roads and different directions can be close. Mapper reports and frequent-mobile streets are possible locations, never confirmed equipment. This database cannot establish overlap with a private navigation app's alerts.

The [DGT camera PDF](https://www.dgt.es/conoce-el-estado-del-trafico/vigilancia-y-control/) of 3 August 2026 lists about 100 fixed cameras by road and kilometre that are missing from the NAP file. They are not imported because the PDF has no coordinates. Barcelona, Valencia and most other cities publish no camera locations as data.

`Spain.json` contains points and source credits. Only high-confidence travel bearings are retained. The importer never infers a speed limit from a road class. Mobile streets have an exclusive UTC expiry at midnight in Madrid after the final announced day. A representative point can miss other parts of a long street. León was stale at the first refresh.

`Roads.json` maps point IDs to a single encoded approach ending near that point, in travel order. In the 17 December import 1,796 sites had a single approach candidate. Sites with two alternatives use the point alone. The maximum measured endpoint offset from the associated point was 39.44 m in the first import.

`Stretches.json` maps [DGT INVIVE](https://nap.dgt.es/es/dataset/tramos-invive) IDs to a Spanish name and a bidirectional road line. The 17 December import kept 1,081 of 1,325 surveillance stretches. Rumbra announces them by default. Lines without matching road geometry were dropped. These are published zones where mobile enforcement is possible, with no information about equipment presence. The road lines approximate the route using OpenStreetMap. Both geometry resources use [encoded polylines](https://developers.google.com/maps/documentation/utilities/polylinealgorithm) with five decimal places, latitude then longitude. See the [upstream geometry methodology](https://github.com/GeiserX/radares-anunciados-ha/blob/main/docs/roads.md).

## Attribution and reuse

The licence summary is in [LICENSE-DATA.md](../LICENSE-DATA.md).

Radares Anunciados, © OpenStreetMap contributors and the sources listed below. The adapted database is offered under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/). [OpenStreetMap attribution](https://www.openstreetmap.org/copyright) covers mapped locations, road geometry and derived attributes. Changes include filtering, grouping street samples, normalizing fields, adding Madrid photo-red records and separating geometry. Source IDs map to credits and links in `Spain.json`. Preserve these credits, the [upstream data terms](https://github.com/GeiserX/radares-anunciados-ha/blob/main/LICENSE-DATA.md) and an unrestricted machine-readable copy under ODbL if distributing the adapted database.

- Dirección General de Tráfico, [fixed and section locations](https://nap.dgt.es/es/dataset/radares-fijos-dgt) and INVIVE road stretches, Creative Commons Attribution.
- Generalitat de Catalunya, Departament d'Interior i Seguretat Pública, Servei Català de Trànsit, [open licence](https://web.gencat.cat/ca/inici/avis-legal). The first snapshot lists 17 September 2026 for the main file and 27 November 2025 for trailer sites.
- Origen de los datos: Ayuntamiento de Madrid, [speed cameras](https://datos.madrid.es/dataset/300049-0-radares-fijos-moviles) and red lights, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- Ayuntamiento de Salamanca, Radares Municipales, fixed layer dated 8 August 2024 and section layer dated 22 January 2025. The [municipal catalogue](https://opendata.aytosalamanca.es/datosabiertos/catalogo/dataset/radares-fijos) lists the [GNU Free Documentation License](https://www.gnu.org/licenses/fdl-1.3.html). A modified version of these records must also be released under the GFDL, as the upstream data terms note.
- Gobierno Vasco / Eusko Jaurlaritza (Trafikoa), Gobierno de Navarra (Visor de Tráfico), © Donostiako Udala – Ayuntamiento de Donostia / San Sebastián. The upstream project cites Spanish public sector reuse rules and [Donostia's own terms](https://www.donostia.eus/es/aviso-legal). Each record keeps its publisher's terms.
- Ayuntamiento de Pamplona / Iruñeko Udala, Control de tráfico. Cinemómetros, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- Origen de los datos: Ayuntamiento de Madrid and Ajuntament de Barcelona, traffic fine details aggregated upstream into frequent-mobile streets. See the upstream status for each build.
- Policía Local de Murcia, weekly street list via La Opinión de Murcia, geometry © OpenStreetMap contributors. Time-limited regional publishers vary with the refresh date. Consult the bundled credits and upstream status for each build.

## Europe

Portugal, France, Italy, Andorra, Belgium, the Netherlands, Luxembourg, Germany, Austria, Switzerland, Ireland and the United Kingdom have no bundled data. The app downloads `<CODE>.json` and `manifest.json` from the [`europe-data` release](https://github.com/alexxtomas/rumbra/releases/tag/europe-data), in the shape of `Spain.json` plus a `country` field ([contract](europe.md#contract-1-country-data-files)). The [Europe camera data workflow](../.github/workflows/europe-data.yml) rebuilds them every Monday at 03:00 UTC and on demand, and never commits them. Run `python3 scripts/import_europe.py --countries FR,IT --out DIR` with Python 3.10+ and no packages to build them locally; the defaults are all twelve countries and `.artifacts/europe`.

### Method

The only source is OpenStreetMap, read through the Overpass API by ISO 3166-1 country area, with three mirrors as fallback. Points must lie inside the country and its European bounding box: islands such as the Azores, Madeira and Corsica stay, overseas regions such as Réunion are dropped.

- `highway=speed_camera` nodes are fixed cameras, or red-light or average-speed points when their `enforcement`, `speed_camera` or `maxspeed:enforcement` tag says so (`traffic_signals`, `average_speed`, the British `SPECS`).
- In [enforcement relations](https://wiki.openstreetmap.org/wiki/Relation:enforcement), `device` members of `enforcement=maxspeed` are fixed cameras and of `traffic_signals` red-light cameras. A device that does both counts as a fixed camera. A device tagged as something else (`highway=speed_display`, crossings, `fake_speed_camera`) is skipped.
- An `average_speed` relation with one `from` and one `to` gives a section marker at each end, like Spain's, placed on the relation's camera when one lies within 150 m of that end. Its other cameras, and those of sections without a single start and end, are section points.
- Cameras tagged as disused, out of order or dummy, mobile cameras and cameras for heights, access or distances are skipped. OSM gives mobile cameras no dates, and the Spain importer drops undated mobile records too. No file has mobile, trailer or reported records.

`limit` is the camera's own `maxspeed`, else the single value its relations agree on. It counts only a plain number: km/h, or mph in GB, where only values written with `mph` are read. `none`, `signals`, variable limits and lists are left out.

`bearing`, the travel direction of the watched traffic, comes only from enforcement relation geometry: the line from the `from` node to the `to` node, or to the device without a `to`, between 20 m and 1 km long. A camera in several relations gets a bearing only when each gives one and they agree within 30 degrees, since a relation without one may watch the other direction. Section markers get none. The node `direction` tag is ignored: the wiki defines it as the way the camera faces, and in the 19 December import it pointed against the relation's traffic in 2,459 of the 4,476 relations whose camera has one. `direction=forward` and `backward` agreed with relation geometry on 114 of 122 cameras, but only 15 of 19 outside Portugal, so they are ignored too.

Same-kind points within 50 m that agree on bearing (both absent, or within 30 degrees) and limit (equal, or one missing) are merged as one camera mapped twice: a node and a relation device, two sections sharing an end, or a camera per carriageway with no direction. Points that disagree stay, since nearby cameras can watch opposite directions. Spain's importer keeps nearby sites of one publisher apart for the same reason.

Names are short English labels for the map, such as `Speed camera A 6 · 110`, with the road `ref` when the camera or its relation's nodes lie on a road and the ref is more than a bare number. The voice never reads them.

Each country is validated before its file is written: every point inside the bounding box, fewer dropped outside it than a quarter of those kept, unique ids, valid kinds, limits and bearings, and at least about half the cameras of the first import. A failing country keeps its previous file in the release, the manifest describes that file, and the workflow run fails so it gets noticed. `generated` is the OSM database time of each country's import.

### Coverage

The 19 December 2026 import:

| Country | Points | Fixed | Section | Red light | With limit | With bearing |
|---|---:|---:|---:|---:|---:|---:|
| Portugal | 308 | 254 | 54 | 0 | 282 | 170 |
| France | 3,991 | 3,365 | 65 | 561 | 3,307 | 2,002 |
| Italy | 5,383 | 4,912 | 107 | 364 | 3,621 | 1,048 |
| Andorra | 30 | 19 | 11 | 0 | 30 | 6 |
| Belgium | 1,664 | 1,236 | 216 | 212 | 1,116 | 387 |
| Netherlands | 625 | 487 | 93 | 45 | 546 | 99 |
| Luxembourg | 39 | 29 | 10 | 0 | 37 | 4 |
| Germany | 5,042 | 4,670 | 17 | 355 | 4,399 | 2,548 |
| Austria | 1,431 | 1,367 | 14 | 50 | 1,166 | 643 |
| Switzerland | 629 | 520 | 3 | 106 | 337 | 230 |
| Ireland | 19 | 11 | 8 | 0 | 16 | 0 |
| United Kingdom | 3,266 | 2,903 | 327 | 36 | 1,926 | 384 |

OpenStreetMap coverage varies a lot by country and by region, and depends on who maps there. A mapped camera is not proof that it exists or works today, and a missing one is not proof of absence: removed cameras can stay on the map. Ireland relies mostly on mobile vans, which these files do not include. Mapping is not the same as permission to warn; the alert policy per country is in [countries.md](countries.md).

Credit: © OpenStreetMap contributors, under the [Open Database License 1.0](https://opendatacommons.org/licenses/odbl/1-0/). See [LICENSE-DATA.md](../LICENSE-DATA.md#country-files-for-the-rest-of-europe).

## Country borders

`Borders.json` holds the borders of the 13 supported countries from [Natural Earth](https://www.naturalearthdata.com/) 1:10m admin-0 countries, version 5.1.2, which is in the public domain. `python3 scripts/borders.py` downloads the pinned GeoJSON and keeps the supported countries. It drops overseas parts outside Europe (the Canaries, Madeira and the Azores stay), simplifies each ring with Douglas-Peucker at 0.001° (about 100 m) and stores the rings as encoded polylines, latitude then longitude, five decimals. The 19 December 2026 build has 182 rings and 23,079 points in 130 KB.

Natural Earth is accurate to about 1 km near borders; [countries.md](countries.md#borders) lists the measured edge cases. The app reads the file offline to pick a country's alert policy and data file, and sends nothing.
