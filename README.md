# Bublex Wall

**Documentation: [aseelert.github.io/ibmas-bublex-wall](https://aseelert.github.io/ibmas-bublex-wall/)** · [Download](https://github.com/aseelert/ibmas-bublex-wall/releases/latest)

A macOS menu bar app that signs in to firewall web portals for you and keeps
those sign-ins alive. Add one wall or several; each is signed in and checked on
its own, in parallel.

**Author:** Alexander Seelert · **Version:** 3.0.1 · **Platform:** Apple Silicon
Macs (arm64 only), macOS 14.0 or later

> A personal utility. Not an official IBM or Palo Alto Networks product, and not
> a VPN: it changes no routes and carries no traffic. It only does what you do
> in the browser when a firewall asks you to sign in.

| Menu bar panel | Settings |
|---|---|
| ![Menu bar panel](docs/images/menu-panel.png) | ![Settings](docs/images/settings-walls.png) |

Pictures are drawn by the app itself from its real views with demo data
(`--render-screenshots`), so they contain no real hosts or names.

## What it does

Some firewalls let traffic through only after you sign in on a web page
("authentication portal"). The sign-in then expires quietly: after sleep, after
a VPN reconnect, after a quiet hour. Bublex Wall posts your saved credentials to
that page, the same request your browser sends, and repeats it whenever the
sign-in may have gone stale.

- **Several walls at once.** Each has its own address, account, timer and
  on/off switch. Duplicate a wall to add a second portal with the same account.
- **A state you can believe.** A sign-in counts only when the portal's answer
  says so. A wrong password that comes back as "HTTP 200 plus the login form
  again" is shown as refused, not as connected.
- **Signs in again when it matters**: when the Mac or its display wakes, when
  the screen is unlocked, when the network changes (Wi-Fi, Ethernet, a VPN
  coming or going), and on a timer you choose per wall.
- **Check target** (optional): an address that only answers while the wall is
  open. With it, a closed wall is noticed within about a minute and reopened.
- **Never hammers a refused password.** A refusal stops the retries and opens
  Settings, so repeated attempts cannot lock your account.
- **Export and import** all walls as one file, with passwords left out or
  encrypted with a passphrase.
- **Open at login**, optional notifications, an activity list, and a
  diagnostics copy that never contains a password.

Details: [docs/features.md](docs/features.md) and
[docs/configuration.md](docs/configuration.md).

## Installing

Download `Bublex Wall 3.0.1.dmg` from the [latest release](https://github.com/aseelert/ibmas-bublex-wall/releases/latest), open it and drag the app
onto **Applications**.

The app is signed locally, not with an Apple Developer ID, so the first launch
needs **right-click → Open → Open**. On a managed Mac, Gatekeeper may refuse it
altogether. See [docs/installation.md](docs/installation.md).

Coming from **IBMAS Firefighter Wall**: quit the old app, start Bublex Wall and
allow the one Keychain prompt. Your firewall, user and password are carried over
as the first wall.

## Building from source

```bash
cd BublexWall
xcodebuild -project BublexWall.xcodeproj -scheme BublexWall \
  -configuration Release -destination 'platform=macOS' build
```

Release packaging: `./scripts/build-dmg.sh`. Logic check against a mock portal
(no Keychain, no real firewall): `./scripts/check-logic.sh`.

## Project layout

```
BublexWall/
  BublexWall.xcodeproj
  Sources/
    BublexWallApp.swift       app entry, menu bar item, Settings window
    WallManager.swift         keeps walls signed in: timers, wake, network changes
    PortalClient.swift        sign-in request, reading the answer, reachability
    ProfileStore.swift        walls in UserDefaults, passwords in the Keychain, export format
    WallModels.swift          wall profile and state types
    MenuPanelView.swift       the dropdown panel
    SettingsView.swift        the Settings window
    BublexTheme.swift         colours, logo, bubbles, controls
    ScreenshotRenderer.swift  --render-screenshots and --demo
  Resources/                  asset catalog, entitlements, Info.plist additions
  LogicCheck/                 command-line check and mock portal
scripts/                      build-dmg.sh, check-logic.sh, make-icon.swift
docs/                         MkDocs source
```

## Security notes

- Passwords live in one macOS Keychain item. Wall settings (address, user name,
  options) live in the app's preferences. Nothing secret is written to a file,
  and an export contains passwords only if you ask, encrypted.
- "Trust this wall's self-signed certificate" (on by default) accepts any
  certificate from that wall's own host. Internal firewalls usually need it, but
  it means the app cannot tell the real firewall from an impostor on the same
  network. Turn it off where the certificate is properly trusted.

More in [docs/security.md](docs/security.md).

## Building the docs site

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-docs.txt
mkdocs serve
```

## Version history

- **3.0** Renamed to Bublex Wall. Several walls in parallel, honest sign-in
  state, re-sign-in on wake, unlock and network change, check targets, export
  and import, new Bublex look.
- **2.0** IBMAS Firefighter Wall: custom menu panel, coloured status icon.
- **1.0** Initial internal build.

Full list: [docs/changelog.md](docs/changelog.md).
