# Comparing navigators

Rumbra takes the destination once and asks four planners for their fastest driving time from the same start. The board ranks every reading, marks the fastest and shows how many minutes it saves over the runner-up. **Go with** opens the fastest installed app unless you tap another row. A Waze, Google or Radarbot row whose app is missing says *App not installed* and is skipped by **Go with**. iOS keeps accepting Apple Maps links after the Maps app is deleted and only shows *No Navigation App Installed*, so Apple Maps has its own **Navigate with Apple Maps** switch in Route settings. Off, its row says *Navigation off* but still shows Apple's time.

| App | Source | Needs |
| --- | --- | --- |
| Apple Maps | MapKit directions | Nothing |
| Waze | Live map web planner in a hidden web view | Network access |
| Google Maps | Google Maps website in a hidden web view, or the Routes API | Network access, optional API key |
| Radarbot | HERE's router, asked from the HERE WeGo website in a hidden web view | Network access |

The web planners are the pages a browser shows, not documented APIs. A change to either site can break a reading. The row then says *Unavailable* and the other apps still rank. Waze's live map ignores the preferences saved in your Waze app, such as avoiding tolls, so the Waze app can choose a different route.

## Radarbot

Radarbot routes with HERE. A packet capture of Radarbot 9.50 planning a route on the iPhone on 18 December 2026 showed requests to `router.hereapi.com` (HERE Routing v8), and its Android app embeds the HERE SDK. The HERE WeGo website calls the same router with a public web key. From the same start to an Alicante supermarket, HERE returned 3 h 35 min and 381.5 km with alternatives 1.5 and 10 minutes slower, and Radarbot's own preview showed 3 h 35 to 36 min, 380 to 381 km, +1 and +10 min. Rumbra therefore loads WeGo in a hidden web view, reuses the key the page loads and asks the router for car routes with live traffic. The row shows HERE's fastest route as Radarbot's time. Radarbot's own settings, such as avoiding tolls, can still make it choose differently.

On iOS Radarbot takes a destination only as a GPX file. Its Siri action *Navigate to* opens it without a route, and its links do nothing: `radarbot://reminder_go_to?lat=…&lon=…`, which starts a route in the Android app, reached the iOS app on 19 December 2026 (the system log showed the open-URL action) and it stayed on its main screen, cold or already running. A GPX with one waypoint, opened in Radarbot from Files, shows the route preview to that point, with **Start** to begin. **Go with Radarbot** uses that: Rumbra sends the GPX as the second line of Rumbra Ir, and the shortcut names it `Rumbra.gpx` and opens it in Radarbot.

## Rumbra Ir

**Go with** runs the **Rumbra Ir** shortcut with two lines:

1. It opens Radarbot, which starts warning about cameras.
2. After 3 s it opens the first line. For **Go with Google Maps** or **Apple Maps** that is the Waze link, so Waze starts guidance behind. For **Go with Waze** it is the Waze link and the second line is `waze://`.
3. After 4 s it opens the second line, the app you drive with, and ends without output. For **Go with Radarbot** the second line is a one-line GPX with the destination. The shortcut sees `<gpx` in it, names it `Rumbra.gpx` and opens it in Radarbot, which shows the route preview. Tap **Start** there. Without Waze behind, the first line is `radarbot://`.

Rumbra starts recording before the handoff and keeps speaking camera alerts behind all of them. With Waze behind Google Maps or Apple Maps, Waze speaks its own directions and may disagree when the routes differ. Set Waze's sound to alerts only if that is distracting, and back when you navigate with Waze. Turn on Radarbot's background alerts once. With **Open Radarbot and Waze behind** off in Route settings, **Go with** opens only the chosen app. Radarbot still goes through the shortcut, because only the shortcut can hand it the GPX.

## Build and install the shortcut

On the Mac, in the logged-in GUI session because signing needs the login keychain:

```sh
python3 scripts/shortcuts.py
```

Signing in *anyone* mode sends the generic template to Apple for validation. It contains Radarbot's bundle identifier and no destinations. Copy `.artifacts/Shortcuts/Rumbra Ir.shortcut` to Rumbra's Documents folder, for example with `xcrun devicectl device copy to --domain-type appDataContainer --domain-identifier com.alexxtomas.rumbra`. Never add `--remove-existing-content true`: it empties the whole app container, including saved drives and settings, not only the destination folder. On the iPhone open Files → On My iPhone → Rumbra, open the file and tap **Add Shortcut**, then **Replace** if an older version exists. Close the shortcut editor afterwards: while it is open, Rumbra's run fails with *Could not find the shortcut*. Rumbra runs it by exact name, so copies named *Rumbra Ir 1* can be deleted. The first run after each import asks to allow opening Waze and the chosen app. Opening the GPX in Radarbot asked nothing on 19 December 2026.

## Privacy

Waze, Google and HERE receive the start and destination coordinates for each plan. The shortcut receives the two lines: app links, or for Radarbot a GPX with the destination's name and coordinates.
