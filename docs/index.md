# Bublex Wall

A macOS menu bar app that signs in to firewall web portals for you and keeps
those sign-ins alive. One wall or several, each signed in and checked on its
own.

**Author:** Alexander Seelert · **Version:** 3.0.1 · **Platform:** Apple Silicon Macs, macOS 14.0 or later

!!! note "What it is not"
    Not an official IBM or Palo Alto Networks product, and not a VPN. It changes
    no routes and carries no traffic. It does what you do in the browser when a
    firewall asks you to sign in, and does it again when the sign-in expires.

| Menu bar panel | Settings |
|---|---|
| ![Menu bar panel](images/menu-panel.png) | ![Settings](images/settings-walls.png) |

## The problem it solves

Some firewalls pass traffic only after you sign in on a web page. That sign-in
expires without telling anyone: after the Mac slept, after the VPN reconnected,
after an hour without traffic. You notice when something stops working.

Bublex Wall keeps a list of such walls. For each one it posts your saved
credentials to the portal, reads the answer to see whether the portal really
let you in, and signs in again whenever the sign-in may have gone stale.

## At a glance

| Topic | What it does |
|---|---|
| **Walls** | Any number, in parallel, each with its own address, account and switch |
| **State** | Taken from the portal's answer, not from the HTTP status |
| **Re-sign-in** | On wake, unlock, network change, and on a timer per wall |
| **Check target** | Optional address behind the wall that proves traffic passes |
| **Refused password** | Never retried; Settings opens instead |
| **Move** | Export and import all walls, passwords optional and encrypted |
| **Storage** | Passwords in the macOS Keychain only |

Start with [Installation](installation.md), then [Configuration](configuration.md).
