# Building from source

## Requirements

- Xcode 16.3 or later
- An Apple Silicon Mac, macOS 14.0 or later

## Build

```bash
cd BublexWall
xcodebuild -project BublexWall.xcodeproj -scheme BublexWall \
  -configuration Release -destination 'platform=macOS' build
```

Or open `BublexWall/BublexWall.xcodeproj` in Xcode and press ⌘R.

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
  BublexWallTests/, BublexWallUITests/   empty Xcode templates
```

## Checking the logic

```bash
./scripts/check-logic.sh
```

Compiles the network and storage code into a command-line program and runs it
against a local mock portal: how answers are read, how credentials are encoded,
reachability, check targets, the export format. No Keychain, no real firewall.
Pass a login page saved from a real portal as an argument to confirm it is not
mistaken for a successful sign-in.

## Trying the interface without a firewall

```bash
"Bublex Wall.app/Contents/MacOS/Bublex Wall" --demo
```

Runs the normal app on fixed demo walls. Nothing touches the Keychain, saved
settings or the network.

## Screenshots

```bash
"Bublex Wall.app/Contents/MacOS/Bublex Wall" --render-screenshots
```

Draws the panel, the Settings tabs and the menu bar icon, light and dark, into
PNG files and quits. The app is sandboxed, so the files land in its container:
`~/Library/Containers/Alexander-Seelert.BublexWall/Data/tmp/bublex-wall-screenshots/`.
Copy the ones the docs use into `docs/images/`.

## App icon

```bash
swift scripts/make-icon.swift BublexWall/Resources/Assets.xcassets/AppIcon.appiconset
```

## Packaging a DMG

```bash
./scripts/build-dmg.sh
```

Builds Release into a throwaway folder, checks that the binary is arm64-only and
carries no `get-task-allow` entitlement, and writes
`dist/Bublex Wall <version>.dmg`.

## This documentation

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-docs.txt
mkdocs serve
```
