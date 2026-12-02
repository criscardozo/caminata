# Caminata

Read `README.md` first: layout, how the app works, Firebase, installing,
the watch app's limits and releases are all there. This file is only what an
agent needs on top of it.

## Working rules

- **Public repo.** Never commit secrets. `GoogleService-Info.plist`, `.env*.local`,
  `.vercel/` and emulator logs are gitignored; `apps/web/firebase-config.js` is
  committed on purpose (public by design, key restricted by HTTP referrer).
- **Free tiers only.** Firebase Spark, Vercel hobby, free Apple account. No
  Cloud Functions, no Blaze. CI (`.github/workflows/ios.yml`, macOS) runs only on
  pull requests and by hand; do not add triggers or workflows without asking.
- **Devices.** Install on Cristian's iPhone **Osaka** only, never on
  **Manhattan**. The watch is **Oslo**. `xcrun devicectl list devices` gives
  their UDIDs. `upd` already installs on Osaka; see README.
- **Every release is tagged** (`vX.Y.Z`) and pushed, with the version bumped in
  `apps/ios/project.yml`.
- **Rules first.** A change to the shape of a walk goes to
  `firebase/firestore.rules`, is tested in the emulator, and is deployed before
  the app build that writes it.
- **Household list** lives in three places (rules, `Household.swift`,
  `app.js`); change all three together.
- UI copy is Spanish (Argentina); code, comments and commit messages are
  English (Australian).
- House conventions (Swift 5.10 with strict concurrency, XCTest, `apps/` layout)
  come from the Kyber session, which is consulted for stack decisions only.
  Caminata shares no database or backend with it.
