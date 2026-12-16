# Changelog

## 3.0.1

- The menu bar bubble is green while every wall is open (it was indigo, which
  read as "not connected" next to the amber and red states).
- A long host name wraps onto a second line in the panel instead of losing its
  middle.
- Settings > General > About shows the version and build, the author, and
  links to the release notes, all releases and the source.

## 3.0

Renamed to **Bublex Wall** (was IBMAS Firefighter Wall). New bundle identifier
`Alexander-Seelert.BublexWall`, new project layout under `BublexWall/`.

Fixed: "Connected" while the wall was closed

- A sign-in used to count whenever the portal answered HTTP 200. Palo Alto's
  portal answers a wrong password with HTTP 200 and the login form again, so
  the app showed "Connected" and never noticed a refusal. The portal's answer
  is now read; see Features, "A state you can believe".
- Nothing re-checked the state after the Mac slept, the screen was locked or
  the VPN reconnected. Walls now sign in again on wake, unlock, session resume
  and any network change, including a VPN interface coming or going while
  Wi-Fi stays up.
- The 10-minute heartbeat only tested whether the portal's port was open, which
  stays true after the session has expired. It is replaced by a light check
  every minute and a full sign-in on a timer per wall (default 15 minutes).
- Passwords containing `&`, `+` or `=` were cut apart by the form encoding and
  could never sign in.
- A request made while the network was still coming back could wait for days
  and leave the app on "Connecting…". Requests now time out, and a sign-in
  stuck for 75 seconds is started over.
- Auto-reconnect gave up for good after six tries. It now slows to one try
  every 5 minutes and keeps going.
- A refused password is never retried on its own, so retries cannot lock the
  account.

New

- Several walls, signed in and checked in parallel, each with its own switch
- Check target: an address behind the wall that proves traffic passes
- Export and import of all walls, passwords optional and encrypted
- Duplicate a wall
- Per-wall form body and success/failure texts for portals other than Palo Alto
- Open at login, notifications, an activity list
- The saved firewall of IBMAS Firefighter Wall is carried over on first start
- `--demo` and `--render-screenshots` launch options, `scripts/check-logic.sh`

Look

- Bublex design: the bubble palette, rounded cards, pastel status pills, light
  and dark
- New logo and app icon: the Bublex mark with a brick wall in the large bubble,
  used in the menu bar as well
- Animations: rising bubbles while signing in, bubbling dots, a ripple on open
  walls, a bobbing small bubble in the menu bar icon; all off with Reduce Motion
- Settings rebuilt as Walls, General and Activity

Changed

- The self-signed certificate exception applies to the wall's own host only
- The `network.server` entitlement is removed; file access is limited to the
  export and import files you choose
- Session delegates are released after each request (they used to accumulate)

## 2.0

- Renamed from the earlier "Firewalll" / "Chemnitz Firewall" builds to
  **IBMAS Firefighter Wall**, with a corrected Xcode project, target, scheme,
  and bundle identifier
- Redesigned the menu bar dropdown as a custom opaque panel instead of the
  system's translucent native menu (which forced low-contrast, washed-out
  colors no matter what was set)
- Fixed the status bar icon never actually showing color — `NSStatusItem`
  forces template/monochrome rendering regardless of SwiftUI's
  `.foregroundColor`; the icon is now a pre-rendered, explicitly
  non-template bitmap
- New wall-and-flame icon with a small colored status badge, both for the
  menu bar and the app icon itself (which previously wasn't wired into the
  build at all, and showed a generic blank icon)
- Settings window changed from a `WindowGroup` (which could spawn duplicate
  windows) to a singleton `Window` scene, and pinned above other apps'
  windows
- Added "Full URL" as an alternative way to enter the server address,
  alongside separate Host & Port fields, with a live preview of the exact
  URL that will be used for login
- Restricted the build to Apple Silicon (`arm64`) only, and hid the app from
  the Dock (`LSUIElement`) as is standard for a menu-bar-only utility
- Bumped `MARKETING_VERSION` 1.0 → 2.0

## 1.0

- Initial internal build.
