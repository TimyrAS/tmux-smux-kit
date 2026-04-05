#!/usr/bin/env bash
# smux-bootstrap.sh — Label agent panes for cross-pane communication via tmux-bridge.
# Safe baseline: labels + verify only. No select-pane -P, no tmux hooks.
# Idempotent — safe to re-run; skips panes already labeled correctly.
#
# Agent names are configurable:
#   SMUX_AGENT_LEFT=claude SMUX_AGENT_RIGHT=codex ./smux-bootstrap.sh
#
# Or with explicit pane targets:
#   ./smux-bootstrap.sh %6 %8

set -euo pipefail

# --- Resolve binaries (tmux, tmux-bridge) ---
KIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=smux-resolve-bins.sh
source "$KIT_DIR/scripts/smux-resolve-bins.sh"

AGENT_LEFT="${SMUX_AGENT_LEFT:-claude}"
AGENT_RIGHT="${SMUX_AGENT_RIGHT:-codex}"

# --- Resolve pane targets ---
if [[ $# -ge 2 ]]; then
  LEFT_PANE="$1"
  RIGHT_PANE="$2"
else
  # Auto-detect: find panes by running process name (skip header)
  LEFT_PANE=$($SMUX_TMUX_BRIDGE list | tail -n +2 | awk -v name="$AGENT_LEFT" '{
    for (i=1; i<=NF; i++) if ($i == name) { print $1; exit }
  }')
  RIGHT_PANE=$($SMUX_TMUX_BRIDGE list | tail -n +2 | awk -v name="$AGENT_RIGHT" '{
    for (i=1; i<=NF; i++) if ($i == name) { print $1; exit }
  }')

  if [[ -z "$LEFT_PANE" ]]; then
    echo "ERROR: Could not find a pane running '$AGENT_LEFT'. Pass targets manually." >&2
    echo "Usage: $0 <left-pane> <right-pane>" >&2
    exit 1
  fi
  if [[ -z "$RIGHT_PANE" ]]; then
    echo "ERROR: Could not find a pane running '$AGENT_RIGHT'. Pass targets manually." >&2
    echo "Usage: $0 <left-pane> <right-pane>" >&2
    exit 1
  fi
fi

# --- Idempotency guard: skip if labels already correct ---
LEFT_CURRENT=$($SMUX_TMUX show -pqv -t "$LEFT_PANE" @name 2>/dev/null || true)
RIGHT_CURRENT=$($SMUX_TMUX show -pqv -t "$RIGHT_PANE" @name 2>/dev/null || true)

if [[ "$LEFT_CURRENT" == "$AGENT_LEFT" && "$RIGHT_CURRENT" == "$AGENT_RIGHT" ]]; then
  echo "Labels already set correctly — nothing to do."
  $SMUX_TMUX_BRIDGE list | grep -E "($AGENT_LEFT|$AGENT_RIGHT|TARGET)" || true
  exit 0
fi

# --- Apply labels ---
if [[ "$LEFT_CURRENT" != "$AGENT_LEFT" ]]; then
  $SMUX_TMUX_BRIDGE name "$LEFT_PANE" "$AGENT_LEFT"
  $SMUX_TMUX set -p -t "$LEFT_PANE" @name "$AGENT_LEFT"
  echo "Labeled $LEFT_PANE -> $AGENT_LEFT"
else
  echo "Skipped $LEFT_PANE (already $AGENT_LEFT)"
fi

if [[ "$RIGHT_CURRENT" != "$AGENT_RIGHT" ]]; then
  $SMUX_TMUX_BRIDGE name "$RIGHT_PANE" "$AGENT_RIGHT"
  $SMUX_TMUX set -p -t "$RIGHT_PANE" @name "$AGENT_RIGHT"
  echo "Labeled $RIGHT_PANE -> $AGENT_RIGHT"
else
  echo "Skipped $RIGHT_PANE (already $AGENT_RIGHT)"
fi

# --- Verify ---
echo ""
echo "Verification:"
$SMUX_TMUX_BRIDGE list | grep -E "($AGENT_LEFT|$AGENT_RIGHT|TARGET)" || true

echo ""
echo "Bootstrap complete. Agents can now communicate via labels."
echo "  bash $KIT_DIR/scripts/smux-send.sh $AGENT_RIGHT \"hello from $AGENT_LEFT\""
echo "  bash $KIT_DIR/scripts/smux-relay-command.sh $AGENT_RIGHT echo hello"
