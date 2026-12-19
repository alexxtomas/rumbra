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

On iOS Radarbot takes a destination only as a GPX file. Its Siri action *Navigate to* opens it without a route, and its links do nothing: `radarbot://reminder_go_to?lat=…&lon=…`, which starts a route in the Android app, reached the iOS app on 19 December 2026 (the system log showed the open-URL action) and it stayed on its main screen, cold or already running. A GPX with one waypoint, opened in Radarbot from Files, shows the route preview to that point, with **Start** to begin. **Go with Radarbot** uses that: Rumbra sends the GPX as the last line of Rumbra Ir, and the shortcut names it `Rumbra.gpx` and opens it in Radarbot.

## Rumbra Ir

**Go with** sends the **Rumbra Ir** shortcut one line per app, in this order:

1. `radarbot://`, when **Camera alerter** is Radarbot in Route settings and Radarbot is installed. Radarbot starts warning about cameras. Rumbra leaves it out when the trip starts in a country whose alert policy is `off` (see [europe.md](europe.md)), because the law there bans camera warnings. Driving with Radarbot stays possible there.
2. The Waze link, when **Guidance behind** is Waze, Waze is installed and you drive with another app. Waze starts guidance to the same destination.
3. The app you drive with: its link, or for **Go with Radarbot** a one-line GPX with the destination.

The shortcut opens the lines in order and waits 3.5 s before each line after the first, so each app can start before the next one comes to the front. A line containing `<gpx` is named `Rumbra.gpx` and opened in Radarbot, which shows its route preview; tap **Start** there. Any other line is opened as a link. The shortcut ends without output, so Shortcuts does not ask to return the last link.

When only the chosen app's link is left, Rumbra opens it directly without the shortcut, for example with both settings at **None** or when Waze is both the navigator and the only companion. Radarbot as the navigator always goes through the shortcut, because only the shortcut can hand it the GPX. The start country is where the iPhone was last located when you tap **Go with**, not a custom planning start.

Both settings are under **When you start** in Route settings: **Camera alerter** is Radarbot or None, **Guidance behind** is Waze or None. They replace the earlier switch **Open Radarbot and Waze behind**. An iPhone that had it off starts with both at None.

Rumbra starts recording before the handoff and keeps speaking camera alerts behind all of them. With Waze behind Google Maps or Apple Maps, Waze speaks its own directions and may disagree when the routes differ. Set Waze's sound to alerts only if that is distracting, and back when you navigate with Waze. Turn on Radarbot's background alerts once.

## Build and install the shortcut

On the Mac, in the logged-in GUI session because signing needs the login keychain:

```sh
python3 scripts/shortcuts.py
```

`--gap` changes the wait between lines, 3.5 s by default. Shortcuts' *Wait* action is a whole-number stepper, so check the imported preview if you pass a fraction. Signing in *anyone* mode sends the generic template to Apple for validation. It contains Radarbot's bundle identifier and no destinations or links. Copy `.artifacts/Shortcuts/Rumbra Ir.shortcut` to Rumbra's Documents folder, for example with `xcrun devicectl device copy to --domain-type appDataContainer --domain-identifier com.alexxtomas.rumbra`. Never add `--remove-existing-content true`: it empties the whole app container, including saved drives and settings, not only the destination folder. On the iPhone open Files → On My iPhone → Rumbra, open the file and tap **Add Shortcut**, then **Replace** if an older version exists. Close the shortcut editor afterwards: while it is open, Rumbra's run fails with *Could not find the shortcut*. Rumbra runs it by exact name, so copies named *Rumbra Ir 1* can be deleted. The first run after each import asks to allow opening each app it opens by link. Opening the GPX in Radarbot asked nothing on 19 December 2026.

## Privacy

Waze, Google and HERE receive the start and destination coordinates for each plan. The shortcut receives the lines: app links, or for Radarbot a GPX with the destination's name and coordinates.
