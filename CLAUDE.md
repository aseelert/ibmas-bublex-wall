# CLAUDE.md

Bublex Wall: a macOS menu bar app that signs in to firewall web portals ("walls")
and keeps the sign-ins alive. Several walls run in parallel. It is not a VPN.
Swift/SwiftUI, single app target, no dependencies, no package manager.

Formerly "IBMAS Firefighter Wall" on IBM's GitHub Enterprise. Since 3.0 the repo
is `github.com/aseelert/ibmas-bublex-wall` and starts from a fresh history.
The repo is **public**: never commit internal hostnames, work e-mail addresses
or anything copied from a real portal. Examples use `example.com`.

## Layout

```
BublexWall/                         <- run xcodebuild from here
  BublexWall.xcodeproj
  Sources/
    BublexWallApp.swift             <- @main, menu bar item, Settings window scene
    WallManager.swift               <- state machine per wall, timers, wake/network triggers
    PortalClient.swift              <- sign-in POST, reading the answer, TCP check, check target
    ProfileStore.swift              <- UserDefaults + Keychain, legacy migration, export format
    WallModels.swift                <- WallProfile, WallState, WallStatus, WallSummary
    MenuPanelView.swift             <- dropdown panel
    SettingsView.swift              <- Settings window (Walls / General / Activity)
    BublexTheme.swift               <- palette, logo, menu bar glyph, bubbles, controls
    ScreenshotRenderer.swift        <- --render-screenshots, --demo
  Resources/                        <- Assets.xcassets, entitlements, Info.plist (ATS only)
  LogicCheck/                       <- main.swift + mock_portal.py for scripts/check-logic.sh
scripts/build-dmg.sh                <- release packaging
scripts/check-logic.sh              <- logic check against a mock portal
scripts/make-icon.swift             <- regenerates the app icon PNGs
docs/                               <- MkDocs source
```

Source files are listed explicitly in `project.pbxproj` (no synchronized folders),
in all three targets. A new file needs a file reference, a build file per target
and an entry in the `Sources` group, or it silently does not compile in.

The build scheme is **shared** (`xcshareddata/xcschemes/`) and must stay that
way; a scheme only in `xcuserdata` (gitignored) breaks fresh clones and
`scripts/build-dmg.sh`.

Build:

```bash
cd BublexWall
xcodebuild -project BublexWall.xcodeproj -scheme BublexWall \
  -configuration Release -destination 'platform=macOS' build
```

## Verifying a change

The Xcode test targets are empty templates. Don't claim tests pass. Use:

1. `./scripts/check-logic.sh` — answer classification, form encoding,
   reachability, check targets, export format, against a local mock portal.
2. `"…/Bublex Wall.app/Contents/MacOS/Bublex Wall" --render-screenshots` — draws
   the real views with demo data (light and dark) into
   `~/Library/Containers/Alexander-Seelert.BublexWall/Data/tmp/bublex-wall-screenshots/`.
   Look at the PNGs; copy the ones the docs use to `docs/images/`.
3. `--demo` — the normal app on demo walls, no Keychain, no defaults, no network.
4. A real launch. It reads the Keychain, so an ad-hoc rebuild raises one
   password prompt that blocks the main thread until answered.

`screencapture` is usually not permitted in agent sessions; the status item's
accessibility name ("Bublex Wall: All walls open") is a usable state readout.

## How "signed in" stays true

This is the reason the app exists; don't weaken any of it.

- **Success is read from the portal's answer, never from the HTTP status.** Palo
  Alto's portal answers a wrong password with HTTP 200 and the login form.
  `PortalClient.classify` is the single place that decides; order matters
  (failure text, 401/403, success text, `respStatus`, password field present).
- **State is re-established** on wake, display wake, unlock, session resume,
  network path change (interface *names* are compared, which is what catches a
  VPN coming or going), a wall-clock gap between ticks, every minute (light
  check) and every `refreshMinutes` (full sign-in).
- **A refused password is never retried automatically** (`needsPassword`,
  `stop`). Retrying can lock the account. Only a user Save starts it again.
- Every run carries a token; a superseded run must not write its result
  (`isCurrent`). Cancel through `connect`/`cancelRun`, not by clearing state.
- App Nap is held off with `beginActivity`; napped timers fire minutes late.
- Requests must keep a resource timeout and `waitsForConnectivity = false`,
  otherwise one can hang for days and pin a wall on "Signing in".

## Release process

Everything below is required.

1. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.pbxproj`
   (all targets, duplicated per configuration), add a `docs/changelog.md` entry,
   update the version in `README.md`, `docs/index.md`, `docs/installation.md`.
2. Commit and push to `main`. This repo pushes directly to `main`.
3. `./scripts/build-dmg.sh` — builds Release into a throwaway derived-data path
   and refuses to package if the binary isn't arm64-only or if `get-task-allow`
   leaked in. Output lands in `dist/` (gitignored).
4. Create or update the release:
   ```bash
   gh release create vX.Y "dist/Bublex Wall X.Y.dmg" \
     --title "..." --target main --notes "..."
   gh release upload vX.Y "dist/..." --clobber   # replace an asset
   ```
5. **Verify the tag points at the commit you shipped.** GitHub builds the
   "Source code" archives from the tag, not from `main`; a fix pushed after
   tagging leaves old source next to a new binary, invisibly.
   ```bash
   git rev-parse vX.Y && git rev-parse HEAD   # must match
   git tag -f vX.Y <commit> && git push -f origin vX.Y   # if not
   ```
6. Verify what was published: download the source archive and the DMG, mount
   the DMG, check entitlements and architecture of the app inside.

`gh` talks to github.com for this repo. The machine is also logged in to
`github.ibm.com`; pass `--repo aseelert/ibmas-bublex-wall` or set
`GH_HOST=github.com` when in doubt. Don't handle tokens for the user.

## Commits

Short imperative subject, body explaining *why* when the diff doesn't.
Add `Co-Authored-By: Claude <model> <noreply@anthropic.com>`.
Commit as the github.com identity (noreply address), never the IBM one.

## Build settings that must not regress

- `ARCHS = arm64`, `EXCLUDED_ARCHS = x86_64`, `VALID_ARCHS = arm64` — Apple
  Silicon only, by decision.
- `MACOSX_DEPLOYMENT_TARGET = 14.0` on *all* configurations.
- `INFOPLIST_KEY_LSUIElement = YES` — menu bar only, no Dock icon.
- `PRODUCT_NAME = "Bublex Wall"` (with the space). `TEST_HOST` paths must match.
- `PRODUCT_BUNDLE_IDENTIFIER = Alexander-Seelert.BublexWall`. Changing it moves
  the sandbox container: saved walls and settings are left behind.
- `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` on **Release** — otherwise Xcode
  injects `get-task-allow`, which lets any process attach a debugger and read
  the passwords out of memory.
- `INFOPLIST_FILE = Resources/Info.plist` next to `GENERATE_INFOPLIST_FILE = YES`.
  The file only carries `NSAppTransportSecurity`; without it, http portals and
  check targets fail.
- Entitlements: sandbox, `network.client`, `files.user-selected.read-write`
  (export/import). Nothing else.

## Platform gotchas (all cost real debugging time)

**Status bar icon color.** `NSStatusItem` renders its image as a monochrome
template and ignores SwiftUI `.foregroundColor`/`.renderingMode`. The icon is a
pre-tinted bitmap with `isTemplate = false` (`MenuBarGlyph.image`). Because of
that it cannot follow the bar's colour by itself; `menuBarIsDark()` picks the
light or dark artwork and the label re-checks it on its clock.

**The icon is the logo.** The menu bar shows the Bublex Wall logo with the
bricks, nothing else; only the small bubble's colour changes with state. Don't
add badges or swap in a different glyph.

**Menu appearance.** `.menuBarExtraStyle(.menu)` forces content onto the
system's translucent material, which washes out custom colours. The app uses
`.window` with its own opaque panel. That style does not dismiss on a click,
hence `closeMenu()`, which closes the panel's own window (captured by
`WindowReader`), not whatever window is key.

**Settings window.** Must be `Window`, not `WindowGroup`, or `openWindow(id:)`
spawns duplicates.

**Keychain prompts.** All passwords are one Keychain item, read once and cached
in `ProfileStore`. An uncached `SecItemCopyMatching` raises a prompt per call on
an ad-hoc build; reads from view bodies once caused a prompt storm. A denied
read is remembered too, and retried only before a user-initiated write.

**Legacy migration.** `migrateLegacyIfNeeded` reads the old `IBMASFirewall`
item: pipe-delimited, 4 *or* 5 fields. Keep both branches.

**Capsule borders.** Use `strokeBorder`, not `stroke`, for outlines on capsules
and rounded fields; `stroke` gets clipped at the edges.

**Bindings into optional state.** The wall editor's bindings read through a
fallback draft. A force-unwrap there crashes when SwiftUI evaluates a binding in
the same update that removes the editor.

**App icon.** `AppIcon.appiconset/Contents.json` needs a `filename` per entry or
`actool` emits no icon without an error. Regenerate PNGs with
`scripts/make-icon.swift`.

**DMG.** No background image on purpose: it needs a `.background` folder that
shows up for anyone with hidden files visible.

## Design

The Bublex look (same palette as the Bublex web app's `--bx-*` variables, in
`BublexTheme.swift`): `BX.bg` page, white rounded cards (radius 18), rounded
display font for names and titles, pastel pills (mint good, butter working,
peach problem, lilac paused), indigo accent. Waiting states show bubbles
(`BubbleDots`, `FlowingBubbles`), never a bare spinner or "Loading…". Hover
controls keep their space when hidden so nothing jumps. Nothing may overlap or
truncate; check light and dark renders after layout changes. Animations respect
Reduce Motion.

## Known limitations

- **Ad-hoc signed** (`CODE_SIGN_IDENTITY = "-"`). Every rebuild changes the
  cdhash, so macOS prompts for the Keychain once per build, and Gatekeeper
  rejects the app on MDM-managed Macs. A real fix needs a paid Developer ID and
  notarization with the user's credentials; don't attempt workarounds.
- **"App doesn't start" is usually not a bug.** No Dock icon, no window. Check
  `pgrep -fl "Bublex Wall"` first. A full menu bar can push the icon off-screen.
- **The accepted-answer path is verified against a mock**, modelled on the Palo
  Alto page. If a real portal's success page ever contains a password field,
  the wall shows "Needs password" although it is signed in; the per-wall
  "Success text" overrides the heuristic.
- **No real tests** in the Xcode targets (see "Verifying a change").

## Docs

MkDocs Material in `docs/`, config in `mkdocs.yml`, theme from the shared kit in `ibmas-datagen-insurance` (`scripts/apply-docs-theme.py <repo> <version> bublexwall`), published by `.github/workflows/docs.yml` to GitHub Pages; preview with `mkdocs serve`.
Screenshots come from `--render-screenshots`. Keep README and `docs/` in sync
when features change.
