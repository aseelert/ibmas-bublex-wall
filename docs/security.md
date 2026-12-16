# Security

## What is stored where

| Data | Place |
|---|---|
| Passwords | One macOS Keychain item (service `BublexWall`), read once per launch and kept in memory |
| Wall settings: name, address, user name, options | The app's preferences (inside its sandbox container) |
| Activity | Memory only, gone when the app quits |

Nothing secret is written to a file. Diagnostics never include a password.

## Export files

An export contains wall settings. Passwords are included only when you turn that
on and choose a passphrase; they are then sealed with AES-256-GCM under a key
derived from the passphrase with PBKDF2-HMAC-SHA256 (310,000 rounds). Without
the passphrase the passwords cannot be read, but the rest of the file (hosts,
user names) is plain JSON, so treat the file as internal.

Importing a file cannot redirect a saved password: if the file changes the
sign-in address of a wall whose password is already on this Mac, that wall
arrives paused until you look at it and switch it on.

## Refused passwords are not retried

After a refusal the app stops, opens Settings and waits for you. It does not
try the same password again on a timer, on wake or on a network change. This
protects the account from being locked by repeated failures.

## App sandbox

The app runs in the macOS App Sandbox with:

- `com.apple.security.network.client`: outgoing connections to portals and
  check targets
- `com.apple.security.files.user-selected.read-write`: only the export file you
  save and the import file you pick

It does not listen on the network; the earlier `network.server` entitlement is
gone.

## Certificates

"Trust this wall's self-signed certificate" is on by default, because internal
firewalls usually present a certificate macOS does not know.

!!! warning "What this means"
    With it on, any certificate is accepted from that wall's own host. The app
    cannot tell the real firewall from something impersonating it on the same
    network, and would send your password to it. Turn the setting off where the
    firewall has a properly trusted certificate.

The exception applies to the wall's host only, not to other hosts a portal may
redirect to. For a check target given as an `https://` URL it applies to that
request as well.

App Transport Security is relaxed for this app (`NSAllowsArbitraryLoads`), since
portals and check targets are addresses you enter and some are plain http. The
editor warns when a sign-in address is `http://`.

## Signing

The DMG is signed ad hoc, not with an Apple Developer ID, and is not notarized:

- Gatekeeper warns on first launch, and may reject the app on managed Macs.
- Each build has a new code identity, so the Keychain asks once after every
  update.
- Release builds do not carry the `get-task-allow` debug entitlement; the
  packaging script refuses to build a DMG that does.

## Reporting a concern

A personal utility without a formal disclosure process. Open an issue in the
repository.
