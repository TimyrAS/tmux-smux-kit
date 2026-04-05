#!/usr/bin/env bash
# smux-send.sh — reliable agent-to-agent send wrapper for tmux-bridge.
# Guarantees the submit step (Enter) and verifies that the message left the input.
#
# Usage:
#   bash smux-send.sh <target> "<message>"
#   bash smux-send.sh codex "please review src/auth.ts"

set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <target> <message>" >&2
  exit 1
fi

# --- Resolve binaries (tmux-bridge) ---
KIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=smux-resolve-bins.sh
source "$KIT_DIR/scripts/smux-resolve-bins.sh"

TARGET="$1"
shift
MESSAGE="$*"

# Portable temp directory: works on macOS and Linux, no hardcoded paths.
TMP_ROOT="${SMUX_TMPDIR:-${TMPDIR:-/tmp}/smux-$(id -u)}"
mkdir -p "$TMP_ROOT"

TMP_BEFORE="$(mktemp "$TMP_ROOT/smux-send.before.XXXXXX")"
TMP_TYPED="$(mktemp "$TMP_ROOT/smux-send.typed.XXXXXX")"
TMP_AFTER="$(mktemp "$TMP_ROOT/smux-send.after.XXXXXX")"
cleanup() {
  rm -f "$TMP_BEFORE" "$TMP_TYPED" "$TMP_AFTER"
}
trap cleanup EXIT

# Step 1: snapshot before
$SMUX_TMUX_BRIDGE read "$TARGET" 40 >"$TMP_BEFORE"

# Step 2: type the message
$SMUX_TMUX_BRIDGE message "$TARGET" "$MESSAGE"

# Step 3: snapshot after typing (message should appear in input)
$SMUX_TMUX_BRIDGE read "$TARGET" 40 >"$TMP_TYPED"

# Step 4: submit
$SMUX_TMUX_BRIDGE keys "$TARGET" Enter
sleep 0.15

# Step 5: verify — snapshot after submit
$SMUX_TMUX_BRIDGE read "$TARGET" 80 >"$TMP_AFTER"

# Delivery check: message should no longer be sitting in the input area.
# Only check the last 8 lines (input zone) to avoid false positives from
# historical content in the scrollback that happens to contain "Pasted text".
# Check 1: tmux paste indicator still present (incl. multiline "+N lines") → retry once
if tail -8 "$TMP_AFTER" | grep -q '\[Pasted text #[0-9]'; then
  $SMUX_TMUX_BRIDGE keys "$TARGET" Enter
  sleep 0.15
  $SMUX_TMUX_BRIDGE read "$TARGET" 80 >"$TMP_AFTER"
fi

# Check 2: if paste indicator persists after retry → fail
if tail -8 "$TMP_AFTER" | grep -q '\[Pasted text #[0-9]'; then
  echo "ERROR: message may still be waiting in input for $TARGET (paste indicator)" >&2
  exit 2
fi

# Check 3: compare before vs after — if after is identical to before,
# the message may have been silently dropped (no visible change at all).
# Exit non-zero: caller must not assume delivery succeeded.
if diff -q "$TMP_BEFORE" "$TMP_AFTER" >/dev/null 2>&1; then
  echo "ERROR: target pane snapshot unchanged after send — delivery unverifiable for $TARGET" >&2
  exit 3
fi

echo "smux-send: delivered to $TARGET"
