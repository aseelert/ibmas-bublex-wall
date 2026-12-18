---
name: repository-notes
description: What ibmas-bublex-wall is, what the factory can and cannot run for it, and the rules every agent follows here. Read before the first change or verdict.
---

# ibmas-bublex-wall in the factory

The repository is a public macOS menu bar app in Swift/SwiftUI that signs in to firewall web portals and keeps the sign-ins alive, plus a MkDocs site. You work in a fresh checkout inside a Linux container with no access to the owner's machine, services or credentials.

- Read CLAUDE.md first: layout, conventions and what must never be committed.
- The factory runs on Linux: there is NO Swift compiler, no Xcode and no macOS. Swift code you change is NOT compiled or run here. Keep Swift changes small and obvious, follow the existing style exactly, and say in the pull request, in bold, that it was not built and that `xcodebuild` and `scripts/check-logic.sh` must be run on a Mac before merging.
- The reviewer gives every pull request that changes a `.swift` file the risk `high`.
- Docs-only changes are fully checked by the `docs` command.
- **This repository is public.** Never write an internal hostname, an employer-internal URL, a work e-mail address, a real customer's or colleague's name, a token, or anything copied from a real system. Examples use `example.com` and fictional names.
- The engine pushes and opens the pull request: never push, never change `.github/workflows/`, never commit `.venv/`, `node_modules/` or build output.
