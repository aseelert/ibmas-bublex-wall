# Installation

## Requirements

- An Apple Silicon Mac (M1 or later). There is no Intel or universal build.
- macOS 14.0 (Sonoma) or later.

## Install from the DMG

1. Download `Bublex Wall 3.0.1.dmg` from the [latest release](https://github.com/aseelert/ibmas-bublex-wall/releases/latest).
2. Open it and drag **Bublex Wall** onto the **Applications** shortcut.
3. Start it from Applications or Spotlight.

### The Gatekeeper prompt

The app is signed locally (ad hoc), not with an Apple Developer ID. The first
time, macOS refuses to open it with a double-click:

1. Right-click (or Control-click) the app in Applications.
2. Choose **Open**.
3. Click **Open** in the dialog.

This is needed once. On a Mac managed by your company, Gatekeeper may reject the
app entirely; that needs a Developer ID build, which this project does not have.

## After starting

There is no Dock icon and no window: look for the Bublex Wall logo in the menu
bar. If the menu bar is full, macOS may push the icon out of sight.

Click the icon, then **Add a wall**. See [Configuration](configuration.md).

Turn on **Open at login** under Settings → General to have it start with the Mac.

## Coming from IBMAS Firefighter Wall

Bublex Wall is the same app under a new name and a new bundle identifier.

1. Quit **IBMAS Firefighter Wall** (its menu → Quit) and remove it from Applications.
2. Start Bublex Wall.
3. macOS asks once whether Bublex Wall may read the old Keychain entry
   "IBMASFirewall". Allow it.

Your firewall address, user name and password become the first wall, named
"IBM firewall". The old Keychain entry is left untouched. If you deny the
prompt, nothing is imported and the app asks again at the next start.

## The Keychain prompt after an update

Because the app is not signed with a Developer ID, every new build looks like a
different app to the Keychain. After installing an update, macOS asks once for
your login password before Bublex Wall can read its saved passwords. Choose
**Always Allow**.
