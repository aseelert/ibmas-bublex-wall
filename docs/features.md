# Features

## The menu bar icon

The Bublex Wall logo: an ink bubble built of bricks, a small bubble, a
highlight and a gold spark. The small bubble shows the state of all walls
together.

![Menu bar icon states](images/menu-bar-icons.png)

| Small bubble | Meaning |
|---|---|
| Indigo | Every enabled wall is open (the logo as drawn) |
| Amber, bobbing | A sign-in is running |
| Amber | Some walls are open, some are not |
| Red | No wall is open, or a wall needs its password |
| Grey | No walls, or all paused |

The icon is drawn as a coloured bitmap. macOS renders menu bar icons as
one-colour templates and ignores colour set in SwiftUI, so the colours are
painted into the image, in a light or dark variant to match the bar.

## The panel

Click the icon for one card per wall:

- a status bubble (check mark, bubbling dots while signing in, a symbol for
  each kind of problem)
- name and address
- one line of state: "Signed in 4 min ago · checked 20 s ago", or what went
  wrong and when the next try is
- a switch that pauses or resumes the wall
- on hover: sign in again, open the portal in the browser, edit

Below the cards: **Reconnect all** (⌘R), **Settings…** (⌘,), copy diagnostics,
quit (⌘Q).

## Several walls in parallel

Bublex Wall is not a VPN, so nothing stops several walls from being open at the
same time. Each wall has its own sign-in, its own timer and its own state; a
problem with one does not hold up the others. **Duplicate** copies a wall with
its password, paused, ready for a different address.

## A state you can believe

A portal answers a wrong password with an ordinary page: HTTP 200 and the login
form again. Earlier versions took any HTTP 200 for success and showed
"Connected" while the wall stayed closed. Now the answer itself is read:

1. Your own **failure text**, if you set one, means refused.
2. HTTP 401 or 403 means refused.
3. Your own **success text**, if you set one, must be present.
4. A Palo Alto portal states its verdict in the page (`respStatus`); "Error"
   means refused, "Challenge" means it wants a second step.
5. Any answer that still contains a password field means the sign-in was not
   accepted.
6. Otherwise the sign-in counts.

## Signing in again when it matters

"Signed in" is re-established, not assumed, on each of these:

| Trigger | What happens |
|---|---|
| Mac wakes from sleep | Full sign-in, a few seconds later so the network is back |
| Display wakes, screen unlocked, screen saver ends, user session resumes | Full sign-in; only a light check if the last sign-in is under 2 minutes old |
| Network changes: Wi-Fi, Ethernet, a VPN interface appearing or going | Full sign-in |
| A gap in the app's own clock | Treated as a sleep nobody announced |
| Every minute | Light check: portal reachable, check target answers |
| Every N minutes, per wall | Full sign-in, so the firewall's session cannot time out |

A sign-in that hangs for more than 75 seconds is started over.

## Check target

Reaching the portal says nothing about whether the firewall lets your traffic
through. A check target is an address that only answers while the wall is open:

- `host` or `host:port`: a TCP connection is opened.
- `http://…` or `https://…`: the page is requested without following
  redirects; being sent to the portal counts as closed.

If the target stops answering, the wall signs in again at once. If it still
does not answer, the wall shows **Not passing** and keeps retrying.

## Retries without lockouts

- Out of reach, a server error, a closed wall: retried after 5 s, 10 s, 20 s,
  40 s, 80 s, 160 s, then every 5 minutes, for as long as **Reconnect on its
  own** is on. A network change or a wake starts over at once.
- A refused password, or a portal asking for a second step: **not retried**.
  Settings opens on that wall with the password field empty. Repeating a wrong
  password is how accounts get locked.

## Export and import

Settings → General → **Export walls…** writes every wall to one JSON file.
Passwords are left out unless you turn on **Include passwords** and give a
passphrase; they are then encrypted (AES-256-GCM, key from PBKDF2-SHA256).

**Import walls…** merges a file: a wall with the same identity is replaced, a
new one is added. A wall arrives paused when its password is not known, and
also when the file changes the address of a wall whose password is already
saved on this Mac.

## Also

- **Open at login.**
- **Notifications** (off by default): a wall that stays closed, opens again, or
  needs its password.
- **Activity**: what happened and when, kept until you quit.
- **Copy diagnostics**: state, settings and recent activity, never a password.
- **Other portals**: the form body and the success and failure texts can be
  set per wall, see [Configuration](configuration.md#other-portals).
- The Settings window stays above other apps' windows.
- Light and dark appearance, and reduced motion when macOS asks for it.
