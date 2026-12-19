# Additional road information in Spain

Research snapshot on 14 December 2026. A publisher appearing on two channels is still one source. A published area indicates a possible location, never current equipment presence. No private accounts, messages or groups were accessed.

## Shipped

Read [data.md](data.md) for all credits. The source of fixed points and road shapes is the packaged snapshot. Municipal schedules can also be updated manually in Alerts. If the optional switch is enabled, opening Rumbra checks for a new snapshot at most once per six hours after a successful download. The iPhone downloads the Radares Anunciados status and country feed, selects only active, date-bounded municipal schedules from healthy sources (Murcia, León and Donostia), and caches the result locally. An unavailable feed leaves the prior data in place. Dates use Europe/Madrid and expired schedules stop triggering. Updates replace the scheduled subset only.

[The DGT XML](https://nap.dgt.es/es/dataset/radares-fijos-dgt) and [the August PDF](https://www.dgt.es/conoce-el-estado-del-trafico/vigilancia-y-control/equipos-y-tramos-de-vigilancia/) have different publication dates and coverage. The app does not import unverified locations from the PDF. Comparing the [Madrid red-light inventory](https://datos.madrid.es/dataset/205193-0-semaforos-foto-rojo) against active point coordinates from [Radares Anunciados](https://geiserx.github.io/radares-anunciados-ha/) gave 29 of 37 with no neighbour within 100 m. This measures a gap in that feed only. Private Radarbot and Waze inventories were unavailable.

## Telegram and original publishers

- [León municipal channel](https://t.me/s/aytoleon?before=1711) publishes schedules. The [December 2026 municipal bulletin](https://www.aytoleon.es/es/actualidad/noticias/articulos/Lists/EntradasDeBlog/Post.aspx?ID=7102) is a useful cross-check when the third-party source is stale. No direct municipal parser ships yet.
- [Robser](https://www.robser.es/paginas/telegram/) has a specialist group with an onboarding assistant. Confirm [reuse terms](https://www.robser.es/paginas/politica-uso.php) before ingesting.
- [SocialDrive](https://t.me/s/SocialDriveES_app) publishes mostly media. Its [provider list](https://socialdrive.es/politica/fuentes-de-datos) includes OSM, Speedcams.eu and SCDB. [Be-Mobile](https://be-mobile.com/solutions) and [Be-Warned](https://be-warned.eu/) are commercial candidates. Personal access and Spanish category coverage are unconfirmed.
- [SAIC Alicante](https://t.me/s/saicalicante) and [Emergencias Sevilla](https://t.me/s/EmergenciasSevilla) offer local safety and closure news. Prefer the [Alicante city publication](https://www.alicante.es/es/contenidos/prevision-cortes-trafico) for structured planning.
- A [Telegram bot](https://core.telegram.org/bots/faq#what-messages-will-my-bot-get) receives channel posts where the bot is a member. Check [content licensing](https://telegram.org/tos/content-licensing) and [bot developer terms](https://telegram.org/tos/bot-developers#4-3-data-scraping) before connecting an authorized channel. This app has no Telegram collector.

## Other candidates

[TomTom safety locations](https://docs.tomtom.com/navigation/ios/guides/navigation/safety-locations) require provider access. [Lufop](https://api.lufop.net/en) has key and volume limits. [OpenStreetMap enforcement relations](https://wiki.openstreetmap.org/wiki/ES:Relation:enforcement) could extend red-light coverage. Require source attribution, direction confidence, expiry and a measured incremental benefit before enabling a new sound category. The app has no radio detection hardware and does not infer a live control from historical observations.
