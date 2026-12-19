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

## Country borders

`Borders.json` holds the borders of the 13 supported countries from [Natural Earth](https://www.naturalearthdata.com/) 1:10m admin-0 countries, version 5.1.2, which is in the public domain. `python3 scripts/borders.py` downloads the pinned GeoJSON and keeps the supported countries. It drops overseas parts outside Europe (the Canaries, Madeira and the Azores stay), simplifies each ring with Douglas-Peucker at 0.001° (about 100 m) and stores the rings as encoded polylines, latitude then longitude, five decimals. The 19 December 2026 build has 182 rings and 23,079 points in 130 KB.

Natural Earth is accurate to about 1 km near borders; [countries.md](countries.md#borders) lists the measured edge cases. The app reads the file offline to pick a country's alert policy and data file, and sends nothing.
