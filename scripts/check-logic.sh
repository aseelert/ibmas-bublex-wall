#!/bin/bash
#
# Compiles the app's network and storage logic into a small command-line check and
# runs it against a local mock portal. No Keychain, no real firewall, no credentials.
#
#   ./scripts/check-logic.sh [saved-login-page.html]
#
# The optional argument is a login page saved from a real portal; the check then
# also confirms that page is not mistaken for a successful sign-in.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_ROOT/BublexWall/Sources"
CHECK="$REPO_ROOT/BublexWall/LogicCheck"
WORK="$(mktemp -d)"
PORT=18473
trap '{ kill "${MOCK_PID:-}" && wait "${MOCK_PID:-}"; } 2>/dev/null || true; rm -rf "$WORK"' EXIT

swiftc -O -o "$WORK/check" "$SRC/WallModels.swift" "$SRC/PortalClient.swift" "$SRC/ProfileStore.swift" "$CHECK/main.swift"
python3 "$CHECK/mock_portal.py" "$PORT" &
MOCK_PID=$!
sleep 1
"$WORK/check" "$PORT" "$@"
