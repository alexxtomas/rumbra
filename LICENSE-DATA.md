# Data license

The code in this repository is under the [MIT License](LICENSE). This file covers the offline road
database the app ships: `Rumbra/Alerts/Spain.json`, `Rumbra/Alerts/Roads.json` and
`Rumbra/Alerts/Stretches.json`.

## The database is under ODbL 1.0

The database is adapted from [Radares Anunciados](https://github.com/GeiserX/radares-anunciados-ha),
OpenStreetMap and Spanish public sources. It is a database derived from OpenStreetMap, so it is
offered under the [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/).

You may copy, share and adapt it. If you publish it, or a database made from it, you must:

- credit it as "Radares Anunciados, © OpenStreetMap contributors and the sources listed in
  [docs/data.md](docs/data.md)";
- offer what you publish under the ODbL too, and keep it open: no technical restrictions without an
  unrestricted copy alongside.

The ODbL covers the database as a collection. Each record stays under its own source's terms, and
every record in `Spain.json` names its source, with credits and links in the same file. Salamanca's
records are under the GNU Free Documentation License, which asks that a modified version be released
under the GFDL as well. The full list of sources, their licences and the changes Rumbra makes is in
[docs/data.md](docs/data.md), and the upstream terms are in
[LICENSE-DATA.md](https://github.com/GeiserX/radares-anunciados-ha/blob/main/LICENSE-DATA.md) of
Radares Anunciados.

`scripts/import_cameras.py` rebuilds the database from the public sources, so this repository also
serves as the unrestricted machine-readable copy.

## Country files for the rest of Europe

The camera files the app downloads for other countries, `<CODE>.json` in the
[`europe-data` release](https://github.com/alexxtomas/rumbra/releases/tag/europe-data), are built
from OpenStreetMap alone by `scripts/import_europe.py`. They are © OpenStreetMap contributors and
offered under the [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/): credit "© OpenStreetMap
contributors" and keep what you publish from them under the ODbL. The release is their unrestricted
machine-readable copy, and the script rebuilds them. See [docs/data.md](docs/data.md#europe).
