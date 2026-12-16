# Configuration

Open **Settings…** from the panel. The **Walls** tab lists your walls on the
left and edits the selected one on the right.

![Settings, Walls tab](images/settings-walls.png)

## Adding a wall

**Add** starts an empty wall. **Duplicate** copies the selected wall, password
included; the copy starts paused.

Changes are applied with **Save & sign in**. Selecting another wall or leaving
the tab saves complete edits and drops incomplete ones.

## Address

**Host & port**: enter both. The sign-in goes to the fixed Palo Alto path:

```
https://firewall.example.com:6081/php/uid.php?vsys=1&rule=0
```

**Full URL**: paste the complete address, for example from the browser's
address bar. It is used exactly as typed, path and query included.

"Signs in at" always shows the address that will really be used. A plain
`http://` address is allowed, with a warning that the password would travel
unencrypted.

## Sign-in

User name and password. The password goes to the macOS Keychain. A user name
with a backslash (`DOMAIN\user`) is sent the way the portal's own page sends it.

When a password is refused, Settings opens by itself on that wall with the
password field empty.

## Keeping it open

| Setting | Meaning |
|---|---|
| **Sign in again** | Off, or every 5, 10, 15, 30 or 60 minutes. Default 15. Choose a value below the firewall's session timeout. |
| **Check target** | Optional. `host:port` or a URL that only answers while this wall is open. See [Features](features.md#check-target). |
| **Certificate** | Trust this wall's self-signed certificate. On by default. See [Security](security.md). |

Wake, unlock and network changes always trigger a sign-in, whatever the timer
says.

## Other portals

The defaults fit a Palo Alto authentication portal. For a different sign-in
page, open **Other portals**:

- **Form body**: what is posted. `{user}`, `{escapedUser}` (backslashes
  doubled) and `{password}` are replaced, form-encoded. Default:

    ```
    inputStr=&escapeUser={escapedUser}&preauthid=&user={user}&passwd={password}&ok=Login
    ```

- **Success text**: if set, the answer must contain it for the sign-in to count.
- **Failure text**: if set, an answer containing it counts as refused.

To find the right values, sign in once in the browser with the developer
tools open and look at the form request and at the page that follows.

## Test

**Test** opens a connection to the portal, and to the check target if one is
set. It does not sign in.

## General

![Settings, General tab](images/settings-general.png)

- **Open at login**
- **Reconnect on its own**: keep retrying while a wall is out of reach.
- **Notifications**
- **Move your walls**: export and import, see [Features](features.md#export-and-import).

## Activity

![Settings, Activity tab](images/settings-activity.png)

Sign-ins, drops and their reasons, newest first. **Copy diagnostics** puts the
state of every wall and the recent activity on the clipboard, without passwords.
