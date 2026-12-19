<div align="center">

<img src="docs/readme/icon.png" width="112" alt="Rumbra app icon">

# Rumbra

**One destination. Four navigators. Drive with the fastest.**

Rumbra is an open-source iPhone app for drivers in Spain and much of Western Europe. It asks Apple Maps, Waze, Google Maps and Radarbot for the same trip, opens the fastest one, and keeps camera alerts, within each country's law, and a private trip journal running behind it.

[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-000000?logo=apple&logoColor=white)](#install)
[![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)](Rumbra)
[![No dependencies](https://img.shields.io/badge/dependencies-none-28E4B7)](Rumbra.xcodeproj)
[![No server](https://img.shields.io/badge/server-none-28E4B7)](#privacy)
[![Code: MIT](https://img.shields.io/badge/code-MIT-blue)](LICENSE)
[![Data: ODbL](https://img.shields.io/badge/data-ODbL%201.0-blue)](LICENSE-DATA.md)
[![13 countries](https://img.shields.io/badge/countries-13-FFAD55)](#countries)
[![7 languages](https://img.shields.io/badge/languages-7-FFAD55)](#countries)

[Features](#features) · [Countries](#countries) · [How it works](#how-it-works) · [Install](#install) · [Use it](#use-it) · [Privacy](#privacy) · [FAQ](#faq)

<img src="docs/readme/hero.jpg" alt="Rumbra recording a drive, comparing four navigators to Segovia, and showing camera alerts in Madrid" width="100%">

</div>

## Why

Navigators disagree. On the same trip at the same minute, Apple Maps, Waze, Google Maps and Radarbot can be several minutes apart, and each picks its own route. Rumbra asks all four before you leave, ranks them, and hands the trip to the winner. While you drive, it records the trip and warns about cameras, so over time you also learn which app predicts your trips best.

<div align="center">
<img src="docs/readme/compare.gif" width="300" alt="Picking Segovia Aqueduct: the four navigators answer within seconds and Apple Maps is marked fastest">
<br><sub>From Madrid to Segovia: four live estimates in about seven seconds.</sub>
</div>

## Features

<table>
<tr>
<td width="50%" valign="top">

### 🏁 Four planners, one tap
Apple Maps, Waze, Google Maps and Radarbot answer with live traffic for the same start and destination. The board ranks them, marks the fastest and shows how many minutes it saves.

</td>
<td width="50%" valign="top">

### 🚀 Go with the winner
One button opens the fastest installed app with the route. If you want, Radarbot starts as a camera alerter and Waze guides behind, so every warning keeps working whichever app you drive with.

</td>
</tr>
<tr>
<td valign="top">

### 📡 Camera alerts within the law
Offline alerts in your language: 2,900+ cameras and 1,081 DGT stretches in Spain, and OpenStreetMap cameras for the other countries, downloaded on demand. Rumbra follows each country's law and says only "danger zone" or stays silent where it must.

</td>
<td valign="top">

### 🧾 Private trip journal
Every drive is recorded on the iPhone with its map, speed and stops, next to what each navigator predicted. Rumbra tracks which app is most accurate on your trips.

</td>
</tr>
<tr>
<td valign="top">

### 🗣️ Siri and Shortcuts
Say *Plan a drive* to compare a recent destination or open a search with the name you gave.

</td>
<td valign="top">

### 🔒 No account, no server
Trips never leave the phone. There is no backend, no analytics and no third-party Swift package.

</td>
</tr>
</table>

## Countries

| | Country | Camera alerts | Data | Units |
| --- | --- | --- | --- | --- |
| 🇪🇸 | Spain | Full | Bundled, official and municipal sources | km/h |
| 🇵🇹 | Portugal | Full | OpenStreetMap, downloaded | km/h |
| 🇦🇩 | Andorra | Full | OpenStreetMap, downloaded | km/h |
| 🇧🇪 | Belgium | Full | OpenStreetMap, downloaded | km/h |
| 🇳🇱 | Netherlands | Full | OpenStreetMap, downloaded | km/h |
| 🇱🇺 | Luxembourg | Full | OpenStreetMap, downloaded | km/h |
| 🇦🇹 | Austria | Full | OpenStreetMap, downloaded | km/h |
| 🇬🇧 | United Kingdom | Full | OpenStreetMap, downloaded | mph |
| 🇫🇷 | France | Danger zones only | OpenStreetMap, downloaded | km/h |
| 🇮🇹 | Italy | Danger zones only | OpenStreetMap, downloaded | km/h |
| 🇩🇪 | Germany | Off by law | None kept | km/h |
| 🇨🇭 | Switzerland | Off by law | None kept | km/h |
| 🇮🇪 | Ireland | Off by law | None kept | km/h |

The comparison works in all of them. **Full** means camera type, distance and position. **Danger zones only** means a single "danger zone" warning, never what or where, as France requires and Italy's law suggests. **Off by law** means no camera alerts at all, no camera data on the phone, and no Radarbot opened as an alerter. Near a border the stricter law applies. The reasoning and sources for each country are in [docs/countries.md](docs/countries.md); this is not legal advice.

**Languages:** English, Spanish, Portuguese, French, Italian, German and Dutch, for both the interface and the voice alerts. Distances and speeds follow your iPhone's region, or the units you pick.

## How it works

```mermaid
flowchart LR
    D(["📍 Destination"]) --> R{{"Rumbra"}}
    R -->|MapKit| A["Apple Maps"]
    R -->|Live map web planner| W["Waze"]
    R -->|Website or Routes API| G["Google Maps"]
    R -->|HERE router| H["Radarbot"]
    A & W & G & H --> B[["Ranked board"]]
    B -->|Go with| S["Rumbra Ir shortcut"]
    S -.->|optional| RB["Radarbot<br/>camera alerts"]
    S -.->|optional| WZ["Waze<br/>guidance behind"]
    S --> F["Fastest app<br/>in front"]
    R -.->|records and warns| J[("Trip journal<br/>on the iPhone")]
```

| Navigator | Where its time comes from |
| --- | --- |
| **Apple Maps** | MapKit directions, with alternatives drawn on the map |
| **Waze** | The public [live map](https://www.waze.com/live-map/) in a hidden web view, signed with the page's own reCAPTCHA token |
| **Google Maps** | The Google Maps website in a hidden web view, or the official [Routes API](https://developers.google.com/maps/documentation/routes) with your own key |
| **Radarbot** | Radarbot routes with HERE, so Rumbra asks HERE's router through the public [HERE WeGo](https://wego.here.com/) website. On a 381 km test the two agreed to the minute |

**Go with** runs the **Rumbra Ir** shortcut. Depending on **Route settings**, it opens Radarbot first as a camera alerter and starts Waze guidance to the same place, then brings your chosen app to the front. With both set to None, the chosen app opens directly. Radarbot takes no destination by link on iOS, so for **Go with Radarbot** the shortcut hands it a GPX file and Radarbot shows its route, ready to start. The details, measurements and edge cases are in [the comparison guide](docs/compare.md).

## Install

Rumbra is not on the App Store. You build it once with Xcode and install it on your own iPhone.

**You need**

- A Mac with Xcode 16 or newer
- An iPhone with iOS 17 or newer and a cable
- An Apple ID. A free one works, but its builds stop opening after 7 days, so you rebuild weekly. A paid developer account lasts a year.
- Optional: Waze, Google Maps and Radarbot on the iPhone. Missing apps still show their time but are skipped by **Go with**.

**1. Get the code**

```sh
git clone https://github.com/alexxtomas/rumbra.git
open rumbra/Rumbra.xcodeproj
```

**2. Sign it**

In Xcode select the **Rumbra** target, open **Signing & Capabilities**, choose your team and change the bundle identifier from `com.alexxtomas.rumbra` to one of your own, such as `com.yourname.rumbra`.

**3. Run it on the iPhone**

Connect the iPhone, turn on **Settings → Privacy & Security → Developer Mode**, pick the iPhone as the run destination and press <kbd>⌘</kbd> <kbd>R</kbd>. The first time, trust your developer certificate under **Settings → General → VPN & Device Management**. Allow precise location while using the app.

**4. Add the Rumbra Ir shortcut**

On the Mac, signed in to iCloud:

```sh
cd rumbra
python3 scripts/shortcuts.py
```

AirDrop `.artifacts/Shortcuts/Rumbra Ir.shortcut` to the iPhone, or save it to iCloud Drive and open it in Files, then tap **Add Shortcut**. Keep the name exactly **Rumbra Ir**. **Go with** needs it to open a camera alerter or Waze behind your app, and to drive with Radarbot. With **Camera alerter** and **Guidance behind** set to None in **Route settings**, other apps open without it. The first run asks to let it open each app: tap **Allow**.

**5. Turn on Radarbot's background alerts**

If you use Radarbot as the camera alerter, turn on its background alerts once, so it keeps warning while another app is in front.

> [!TIP]
> Want Google's official numbers instead of its website? Paste a [Routes API](https://developers.google.com/maps/documentation/routes/usage-and-billing) key in **Route settings**. It stays in the device-only Keychain. Restrict it to the Routes API and your bundle identifier, as Google may charge for requests.

## Use it

<table>
<tr>
<td align="center" width="25%"><img src="docs/readme/home.png" alt="Where to? screen with search and recent destinations"><br><b>1. Plan</b><br><sub>Search a place while parked, or tap a recent one.</sub></td>
<td align="center" width="25%"><img src="docs/readme/trip.png" alt="Trip detail with map, stats and each app's prediction against the recorded time"><br><b>2. Review</b><br><sub>Each app's prediction against the time you really took.</sub></td>
<td align="center" width="25%"><img src="docs/readme/alerts.png" alt="Alerts screen with voice alerts and camera categories"><br><b>3. Tune alerts</b><br><sub>Mute the voice or turn categories off.</sub></td>
<td align="center" width="25%"><img src="docs/readme/settings.png" alt="Route settings with the source of each estimate"><br><b>4. Choose behaviour</b><br><sub>See each source and what opens behind.</sub></td>
</tr>
</table>

1. **Pick a destination.** Within seconds the board lists every navigator's fastest time with live traffic, the main roads and the distance. A custom start point is available for planning.
2. **Tap Go with.** Rumbra starts recording, then the shortcut opens your camera alerter and guidance app behind, if any, and the winner in front. Tap another row to drive with a different app, or choose **Record only** from the menu.
3. **Drive.** Rumbra speaks camera alerts in your language behind the navigator, as far as the country's law allows. Rumbra itself gives no turn-by-turn directions.
4. **Arrive.** Rumbra ends the drive after 90 seconds stopped near the destination, or when you tap **End drive**.
5. **Compare.** **Trips** shows the route, speed and stops of each drive next to every app's prediction, and the average gap per app across your trips. Swipe left to delete a trip.

## Privacy

- Trips are stored only on the iPhone, excluded from backups and encrypted until first unlock. Deleting the app erases them.
- Each plan sends the start and destination coordinates to Waze, Google and HERE, the same as using their websites. Apple handles place search and MapKit routing.
- The navigator you open receives the destination. Radarbot receives it only with **Go with Radarbot**.
- Country camera files and optional municipal updates are public files: downloading them sends no location or identifier.
- No analytics, no account, no server.

## Camera data

Spain's offline database ships inside the app and is rebuilt from public sources with `python3 scripts/import_cameras.py`. The other countries' files are built weekly from OpenStreetMap by `scripts/import_europe.py` and a GitHub Actions workflow, published as the [`europe-data` release](https://github.com/alexxtomas/rumbra/releases/tag/europe-data), and downloaded by the app when you are in, or plan a trip to, that country. OpenStreetMap coverage varies a lot between countries, and a mapped camera is not proof that it works.

Spain:

| Category | Records | Meaning |
| --- | ---: | --- |
| Fixed cameras | 2,280 | Published camera locations or mapped housings |
| Average speed | 393 | Section markers |
| Red lights | 101 | Madrid municipal records and OpenStreetMap enforcement cameras |
| Trailer sites | 53 | Published potential trailer sites in Catalonia |
| Mapper reports | 35 | Open OpenStreetMap notes, unconfirmed |
| Frequent mobile | 33 | Streets with repeated speed fines in Madrid and Barcelona |
| Announced mobile | 19 | Municipal schedules, updatable from the app |
| DGT stretches | 1,081 | INVIVE surveillance zones where mobile enforcement is possible |

Main sources: [Radares Anunciados](https://github.com/GeiserX/radares-anunciados-ha), [DGT](https://nap.dgt.es/es/dataset/radares-fijos-dgt), Servei Català de Trànsit, the city councils of Madrid, Pamplona and Salamanca, and © [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors. Full credits, dates and licences are in [docs/data.md](docs/data.md).

> [!IMPORTANT]
> Rumbra warns from a published database. It is not a radar detector, which is illegal in every supported country. Positions, directions and road matching are approximate: parallel roads, tunnels and bends can cause missed or extra warnings. Plan while parked, and always follow road signs.

## FAQ

<details>
<summary><b>Which countries does it support?</b></summary>

The comparison works wherever the four planners work. Camera alerts, the voice and the legal rules cover the 13 countries in [Countries](#countries). Elsewhere Rumbra compares and records, without camera alerts.
</details>

<details>
<summary><b>Do I need all four apps installed?</b></summary>

No. Every row still shows its time, and **Go with** skips apps that are not installed. With none installed you can still record drives and get alerts.
</details>

<details>
<summary><b>Why can the app choose a different route than the board?</b></summary>

The board reads each planner's web defaults. Your app may have tolls or motorways avoided in its own settings, and every app recalculates when it starts guidance.
</details>

<details>
<summary><b>Why is it not on the App Store?</b></summary>

Rumbra reads public web planners in hidden web views and relies on a personal shortcut. That works for a build you make yourself, not for a store app. Waze, Google or HERE can change their pages at any time; the affected row then says *Unavailable* and the others keep ranking.
</details>

<details>
<summary><b>How do I know Radarbot's time is right?</b></summary>

Radarbot calculates its routes with HERE. A packet capture showed its requests to HERE's router, and on 18 December 2026 HERE and Radarbot's own preview matched within a minute on a 381 km trip, alternatives included. Radarbot's own settings, such as avoiding tolls, can still change its choice.
</details>

## Project layout

```text
Rumbra/
├── Plan/          planner screen, ranked board, web planners for Waze, Google and HERE, Siri intent
├── Trips/         recording, journal, trip detail and per-app accuracy
├── Alerts/        camera index, countries, borders and law, downloads, voice phrases, the offline database
└── *.lproj/       the interface in seven languages
scripts/
├── import_cameras.py   rebuilds Spain's offline database from public sources
├── import_europe.py    builds the other countries' files from OpenStreetMap
├── borders.py          simplifies Natural Earth borders for offline country lookup
└── shortcuts.py        generates and signs the Rumbra Ir shortcut
docs/              comparison guide, data sources, research and end-to-end checks
```

## Contributing

Issues and pull requests are welcome. Rumbra is tested end to end on a real iPhone and the simulator rather than with unit tests: [docs/e2e.md](docs/e2e.md) lists the checks and how to repeat them. Refresh the camera data with `python3 scripts/import_cameras.py` and review source dates and licences before each release.

## License

The code is under the [MIT License](LICENSE). The bundled camera database is under the [Open Database License 1.0](LICENSE-DATA.md), with each record keeping its source's terms.

Rumbra is an independent project, not affiliated with or endorsed by Apple, Google, Waze, Radarbot, HERE or OpenStreetMap. Their names are used only to identify the services Rumbra compares.

<div align="center">
<sub>Made in Spain with SwiftUI · If Rumbra saves you a few minutes, a ⭐ helps others find it.</sub>
</div>
