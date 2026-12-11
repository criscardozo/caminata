# Caminata

An iOS app that records the GPS route of a walk, draws it on a map, and hands
you the map image ready to email — plus a small web page for looking back
through the walks you have finished.

Press **Play** and Caminata starts recording your position, including with the
screen locked. Press **Stop** and it renders your route onto a map snapshot,
exports a GPX track, and opens the Mail composer with both attached. If you are
signed in, the summary and the route also go up to Firestore, where the web
history reads them.

A walk can be paused and resumed. While one is running, the lock screen and the
Dynamic Island show it as a Live Activity, and a small Apple Watch app follows
it and can pause it.

It is a household app, not a public one: two Google accounts can sign in, and
both see the same history.

## Layout

```
apps/ios/       the app: project.yml, Caminata/, CaminataTests/,
                CaminataWidgets/ (Live Activity), CaminataWatch/ (watch app),
                Shared/ (code the three targets compile in)
apps/web/       the history page, no build step
firebase/       firebase.json, firestore.rules, firestore.indexes.json
icon/           the master icon and the script that derives the rest
.github/        CI
```

One directory per artefact that is built and deployed on its own; anything that
belongs to the repo rather than to an artefact lives at the root. The Firestore
rules sit under `firebase/` even though the web page is what reads them,
because they are the project's, not the page's.

The web is served by Vercel and Firebase does the data, so `firebase.json`
holds only `firestore` and can sit with the rules it names. Firebase Hosting
refuses a `public` path outside the directory holding the config, so a
`hosting` block here would force the config up to the root to reach
`apps/web` — worth knowing before adding one back.

## How it works

- **Recording** — `LocationTracker` wraps `CLLocationManager` at `Best`
  accuracy (not `BestForNavigation`, which is meant for a phone charging in a
  car) with automatic pausing disabled, because iOS does not reliably resume
  it mid-walk. When-in-use authorisation plus the `location` background mode is
  enough to keep updates flowing in the background, so the app never asks for
  always-on location. Stop asks for confirmation, and a walk stopped before
  its first fix is not kept. Every screen times a walk from Play, minus pauses.
- **Filtering** — `LocationPointFilter` drops fixes that are inaccurate (worse
  than 50 m), out of order, within 3 m of the previous one (standing-still
  jitter), or implausibly fast (a GPS teleport). Age is only checked for the
  first fix of a walk: iOS hands over everything it buffered while the app was
  asleep, and those are legitimately old.
- **Durability** — `WalkStore` writes each accepted point to an append-only file
  and flushes it immediately. If the app is killed mid-walk the route is still on
  disk, a half-written last line is discarded on load, and the walk is picked back
  up on the next launch (unless it was abandoned more than 30 minutes ago).
- **The map image** — `MapSnapshotRenderer` fetches Apple map tiles via
  `MKMapSnapshotter` and projects the route into image space;
  `RouteOverlayDrawer` composites the line, its light outline, start and end
  markers and a caption. No API key, no billing, no request quota.
- **Sending** — `MFMailComposeViewController` is prefilled with the PNG and the
  GPX. No backend, no SMTP credentials, no secrets in the repo.
- **The cloud** — only a summary and a simplified route travel, a few kilobytes
  a walk; the raw fixes stay on the phone, where the GPX already covers them. A
  stop happens wherever the walk ended, which is where there is least likely to
  be signal, so a failed upload is not an error — the walk stays queued and
  `WalkUploader` sends it next time the app opens. A backlog stops at the
  first walk that cannot get through, except one Firestore refuses outright:
  that one is skipped and the older ones still go. `CloudWalk` trims a walk to
  the limits the rules enforce (route, breaks, name) so that should not happen.

- **Pausing** — a walk keeps a list of pauses (`WalkPause`). While paused the
  tracker drops to 3 km accuracy instead of stopping, so iOS keeps the app
  alive; any fix that arrives is rejected. Time inside a pause does not count,
  and no distance is drawn or counted across one: the route is split into
  stretches (`Walk.segments`), drawn with a gap between them. In Firestore the
  route stays one flat list and `breaks` holds the index where each later
  stretch begins, and `pausedTime` the seconds spent paused, so the history on
  both sides shows how long the walk took without the coffee in the middle.
- **Lock screen, Dynamic Island, watch** — `LiveBroadcaster` publishes a
  `LiveWalkState` to the Live Activity (`WalkLiveActivity`, ActivityKit) and to
  the watch (`WatchLink`, WatchConnectivity application context). The clock
  runs on its own from `clockStart` and freezes at `pausedAt`, so updates go
  out only on a pause change or every 15 s, plus every 2 min to keep the
  activity's stale date (5 min) fresh: if the app dies mid-walk, the lock
  screen says to reopen it instead of running a clock nothing is recording.
  The lock screen and the expanded Dynamic Island have a Pause/Resume button,
  a `LiveActivityIntent` that runs in the app; the watch sends `pause`/`resume`
  as messages, and both reach `TrackingViewModel` through the same handler,
  which is why the model is made once, in `CaminataApp`. The phone does all the
  recording. While walking they show the elapsed time large and the distance
  small, no pace; the finished-walk summary keeps the pace.
- **One shared history** — every walk lives in a single `walks/{walkId}`
  collection. Only `cardozocristian@gmail.com` and
  `pereznatalialourdes@gmail.com` get in. The list is in three places that must
  agree: `firebase/firestore.rules` (the one that enforces it),
  `apps/ios/Caminata/Cloud/Household.swift` and `HOUSEHOLD` in
  `apps/web/app.js` (those two only explain the refusal to anyone else).
- **Names and colour** — a walk is named after the suburb it started in
  (`CLGeocoder`; retried on the next launch if there was no signal), and can be
  renamed on the web or on the phone (long press in the history). The route
  colour and whether the emailed image carries a caption (off by default) are
  in Settings; each walk keeps the colour it was recorded in. The phone writes
  with `merge: true` and leaves `name` out unless the name changed on the
  phone, so it never overwrites a name set on the web.
- **Catch-up uploads** — `CloudWalk.format` is the shape of the document;
  each walk records the format it went up as (`cloudFormat`). Bumping it sends
  the walks that lack something up again, once, without their name.
- **Deleting** — on the phone it removes the walk everywhere, and needs a
  signed-in account for an uploaded walk. On the web it removes only the cloud
  copy; the phone keeps its own.
- **No signal at the end** — if the map tiles cannot be fetched, the route is
  drawn on a plain background and the summary says so; reopening the walk from
  the history draws it on a map.

There are no Cloud Functions. The phone writes to Firestore directly and the web
page reads directly, with `firebase/firestore.rules` as the only thing standing
between them — which is why the rules validate the shape of a walk rather than
taking it on trust. That keeps the whole thing inside the free Spark plan.

## Icons

`icon/caminata.svg` is the master. Everything else is generated from it:

```sh
brew install librsvg imagemagick
./icon/generate.sh
```

That writes the iOS app icon and the web favicons, touch icon and manifest
icons. The PNGs are committed so neither build depends on rsvg-convert, but
they are generated files — edit the SVG and re-run the script, never the PNGs.

The icon draws what the app draws: a route haloed in white, red at its core,
green where the walk started and dark where it ended, in the same three colours
the map image and the web history use.

## Requirements

- Xcode 16 or later, iOS 17+ deployment target, watchOS 10+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) — the `.xcodeproj` is
  generated, not committed
- An Apple Developer account is **not** needed to build or to run in the
  Simulator, only to install on a physical device

## Getting started

```sh
brew install xcodegen
cd apps/ios
xcodegen generate
open Caminata.xcodeproj
```

XcodeGen's paths are relative to `apps/ios/project.yml`, so run it from there.
The signing team (`FA737M2U79`, the free personal team) is set in
`project.yml`, so there is nothing to pick in Xcode.

`apps/ios/Caminata/Resources/Info.plist` is generated by XcodeGen from the
`info:` block in `project.yml` — edit `project.yml`, not the plist.

Firebase is optional. Without it the app records, draws and emails a walk
exactly as it always did, and only the web history is missing: every cloud path
goes through `FirebaseBootstrap.isConfigured`, and the account button is hidden
altogether in a build with no configuration.

## Wiring up Firebase

Everything below is on the free Spark plan. Nothing here needs Blaze.

1. Create a Firebase project, then enable **Authentication → Google** and
   **Firestore** (production mode).
2. Add an iOS app with bundle ID `dev.cardozo.caminata`, download
   `GoogleService-Info.plist` and drop it in `apps/ios/Caminata/Resources/`.
   It is deliberately not committed — see below.
3. Copy `REVERSED_CLIENT_ID` out of that file into `GOOGLE_REVERSED_CLIENT_ID`
   in `apps/ios/project.yml`, then re-run `xcodegen generate`. Google Sign-In
   hands control back through that URL scheme, and it is the one value that
   cannot be read at runtime.

   **Re-copy it whenever you register a new app in Firebase.** A new app gets a
   new OAuth client, so replacing only `GoogleService-Info.plist` leaves the old
   scheme registered and sign-in rejected. The app checks the two against each
   other before it opens the sheet and names the scheme it expected, rather than
   letting Google refuse with no explanation.
4. Add a **Web** app, and paste its config into `apps/web/firebase-config.js`.
   Those values are public by design and this one **is** committed, unlike the
   iOS plist: the file is served verbatim to every visitor, so keeping it out of
   the repo would buy nothing. Firestore is guarded by the rules.
5. Deploy the rules, and the page:
   ```sh
   firebase deploy --config firebase/firebase.json --only firestore:rules
   vercel deploy --prod --cwd apps/web
   ```

Sign in with the same Google account on the phone and on the web, and the
history lines up.

The live history is at <https://caminata.cardozo.dev>.

### Adding a domain

Three places have to agree, and the sign-in fails at whichever one is missed:

- **Vercel** — `vercel domains add <domain> caminata`, then the DNS record it
  asks for.
- **Firebase Auth authorised domains** — otherwise the Google popup refuses to
  open.
- **The browser API key's HTTP referrers** — restricted to the live domains, so
  a scraped copy of `firebase-config.js` cannot spend the project's free tier
  from somewhere else. Everything else gets `403 blocked`.

## Tests

```sh
cd apps/ios
xcodebuild test -project Caminata.xcodeproj -scheme Caminata \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

CI runs the same build and test suite and uploads the map images the tests
generate, so you can see a rendered route without a Mac. Download them from the
workflow run's **Artifacts** section.

It runs on pull requests and on demand, not on push: the job needs a macOS
runner, and those are only free because this repo is public. Artifacts in a
public repo are downloadable by anyone, so the upload is the rendered images
and nothing else — the full `.xcresult` stays on the runner, and the build
output is already in the job log.

Tests that need Apple's map tiles skip themselves when the network is
unavailable; the drawing they cover is tested separately against a synthetic
base image. Nothing in the suite touches Firebase: the upload rules are
exercised against a stub.

Simulator names change with each Xcode; `xcrun simctl list devices available`
shows the current ones.

The rules are not in the Xcode suite. `firebase/test-rules.sh` runs them
against the Firestore emulator (on 8187, since 8080 is often taken here) with
unsigned ID tokens forged for each case: both household accounts, an
outsider, an unverified email, and documents that are too big or the wrong
shape. Add a case with every change to the rules, run it, and deploy the rules
**before** a build that writes a new field reaches the phone, or its uploads
will be refused. The standalone `firebase` binary in `/usr/local/bin` is
x86_64 and needs Rosetta; the script falls back to `npx firebase-tools`, and
so can a deploy.

`vercel.json` sends a `Content-Security-Policy-Report-Only` header: it blocks
nothing, it only logs to the browser console what an enforced policy would
block. Once a session of signing in, browsing and downloading an image logs
nothing, rename it to `Content-Security-Policy`.

The web page has no build and no test suite. To look at it:

```sh
python3 -m http.server 8000 --directory apps/web
```

## Verifying background tracking

Background location behaviour cannot be verified in the Simulator or in CI — it
depends on how iOS schedules the app under real conditions. Run the app on a
physical device, start a walk, lock the screen, and walk for ten minutes or so.
The blue location indicator should stay visible and the distance should keep
climbing.

In the Simulator you can still exercise the flow with **Debug → Simulate
Location**.

## Installing on the phone

There is no App Store build: the app is sideloaded with the free Apple account,
which means:

- **The signature lasts 7 days.** After that the app stops opening until it is
  installed again. Xcode reuses a cached profile even when it has a day left,
  so a fresh install does not always reset the clock. Deleting the cached
  `dev.cardozo.caminata*` profiles from
  `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` forces new ones,
  but only do it with the Apple ID signed in under Xcode → Settings →
  Accounts; without it nothing can be signed until it is.
- **At most 3 sideloaded apps per device.**
- **It goes on Cristian's iPhone, Osaka, only.** Not on Manhattan.

On this Mac `upd` (in the dotfiles repo, `scripts/caminata-ios-bg.sh`) pulls
`main`, builds and installs on Osaka in the background whenever Osaka is
available and the working tree is clean, and posts a notification. Log:
`~/Library/Logs/caminata-install-ios.log`. By hand:

```sh
cd apps/ios && xcodegen generate
xcodebuild -project Caminata.xcodeproj -scheme Caminata -configuration Debug \
  -destination 'id=<iPhone UDID>' -derivedDataPath /tmp/caminata-dd \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
xcrun devicectl device install app --device <iPhone UDID> \
  /tmp/caminata-dd/Build/Products/Debug-iphoneos/Caminata.app
```

### The watch app

The watch app is embedded in the iPhone app, but **with a free account it
cannot be installed from the iPhone**: the Watch app's Install button spins and
gives up, and the watch logs `MIInstallerErrorDomain 111` ("authorized by a free
provisioning profile, but apps validated by those are not allowed to be
installed from this source"). Only Xcode installing straight onto the watch
works, which needs:

1. The watch paired with this Mac: Developer Mode on, the iPhone connected and
   unlocked with Bluetooth on, the watch unlocked on the same Wi-Fi, and the
   watch selected in Xcode → Devices and Simulators, accepting **Trust** on it.
   If it is rejected with `RemotePairingError 1035`, clear the watch's trusted
   computers (Settings → Developer) and run
   `xcrun devicectl manage unpair --device <watch UDID>` before pairing again.
2. Its UDID in the profile: build the `CaminataWatch` target once for the watch
   with `-allowProvisioningDeviceRegistration`.
3. `xcrun devicectl device install app --device <watch UDID>
   /tmp/caminata-dd/Build/Products/Debug-iphoneos/Caminata.app/Watch/Caminata.app`

As of December 2026 the Mac has never held a working connection to the watch
(Oslo) long enough to install, so the watch app has never run on hardware. Once
it does, it needs the same 7-day reinstall.

## Releases

Every version that goes to the phone is tagged (`v0.1.0` … `v0.5.0`) and
pushed. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in
`apps/ios/project.yml`. The web deploys itself: Vercel builds every push to
`main` (root `vercel.json`, `outputDirectory: apps/web`).
