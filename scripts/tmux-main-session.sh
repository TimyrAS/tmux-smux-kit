#!/usr/bin/env bash
# tmux-main-session.sh — Entrypoint for terminal emulators (Ghostty, iTerm, etc.).
#
# First window: creates session with claude (left) + codex (right) panes.
# Additional windows: creates independent numbered sessions (main-2, main-3, ...).
#
# Restore mode (Ghostty): if a session group (main, main-2, main-3, ...) exists
# with all sessions detached, the launcher restores each sibling as a Ghostty tab
# via AppleScript, then attaches the base session in the current tab.
#
# Sets project-scoped @smux_* metadata on each pane at creation time.
#
# All paths configurable via env vars with sensible defaults.
# Set as your terminal's startup command:
#   Ghostty: command = /path/to/tmux-main-session.sh
#   iTerm:   Login shell → Send text at start: /path/to/tmux-main-session.sh
#
# Restore env (set by launcher, not by user):
#   TMUX_MAIN_RESTORE_CHILD=1              — this tab is a restore child
#   TMUX_MAIN_RESTORE_TARGET=<session>     — attach to this session only

set -euo pipefail

# --- Resolve binaries ---
KIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -f "$KIT_DIR/scripts/smux-resolve-bins.sh" ]]; then
  # shellcheck source=smux-resolve-bins.sh
  source "$KIT_DIR/scripts/smux-resolve-bins.sh"
  TMUX_BIN="${SMUX_TMUX:-/opt/homebrew/bin/tmux}"
  TMUX_BRIDGE_BIN="${SMUX_TMUX_BRIDGE:-}"
else
  TMUX_BIN="${TMUX_BIN:-/opt/homebrew/bin/tmux}"
  TMUX_BRIDGE_BIN="${TMUX_MAIN_TMUX_BRIDGE_BIN:-$HOME/.smux/bin/tmux-bridge}"
fi

# --- Config ---
SESSION_NAME="${TMUX_MAIN_SESSION:-main}"
PROJECT_DIR="${TMUX_MAIN_PROJECT_DIR:-$HOME}"
AGENT_LEFT="${SMUX_AGENT_LEFT:-claude}"
AGENT_RIGHT="${SMUX_AGENT_RIGHT:-codex}"
CLAUDE_BIN="${TMUX_MAIN_CLAUDE_BIN:-$HOME/.local/bin/claude}"
CODEX_BIN="${TMUX_MAIN_CODEX_BIN:-$HOME/.local/bin/codex}"

# --- Project identity ---
PROJECT_ROOT="${SMUX_PROJECT_ROOT:-$PROJECT_DIR}"
PROJECT_ID="${SMUX_PROJECT_ID:-$(basename "$PROJECT_ROOT")}"

# --- Restore child mode: just attach to target session ---
if [[ "${TMUX_MAIN_RESTORE_CHILD:-}" == "1" && -n "${TMUX_MAIN_RESTORE_TARGET:-}" ]]; then
  if "$TMUX_BIN" has-session -t "$TMUX_MAIN_RESTORE_TARGET" 2>/dev/null; then
    exec "$TMUX_BIN" attach-session -t "$TMUX_MAIN_RESTORE_TARGET"
  else
    echo "ERROR: restore target session '$TMUX_MAIN_RESTORE_TARGET' does not exist." >&2
    exit 1
  fi
fi

# --- Helper: collect sibling sessions in the group ---
_collect_siblings() {
  # Returns sibling session names (main-2, main-3, ...) sorted naturally.
  "$TMUX_BIN" list-sessions -F '#{session_name}' 2>/dev/null \
    | grep -E "^${SESSION_NAME}-[0-9]+\$" \
    | sort -t- -k2 -n
}

# --- Helper: count total attached clients across session group ---
_group_attached_clients() {
  local total=0
  local count
  # Base session
  count=$("$TMUX_BIN" list-clients -t "$SESSION_NAME" 2>/dev/null | wc -l | tr -d ' ')
  total=$((total + count))
  # Siblings
  local sib
  for sib in $(_collect_siblings); do
    count=$("$TMUX_BIN" list-clients -t "$sib" 2>/dev/null | wc -l | tr -d ' ')
    total=$((total + count))
  done
  echo "$total"
}

# --- Helper: spawn Ghostty tabs for sibling sessions via AppleScript ---
_ghostty_restore_siblings() {
  local siblings="$1"
  local self_script
  self_script="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"

  # Check prerequisites: macOS + osascript + Ghostty running
  if ! command -v osascript >/dev/null 2>&1; then
    echo "WARNING: osascript not available — skipping sibling tab restore." >&2
    return 1
  fi
  if ! osascript -e 'tell application "System Events" to (name of processes) contains "Ghostty"' 2>/dev/null | grep -q true; then
    echo "WARNING: Ghostty not running — skipping sibling tab restore." >&2
    return 1
  fi

  local sib
  for sib in $siblings; do
    osascript <<APPLESCRIPT
tell application "Ghostty"
  set cfg to new surface configuration
  set command of cfg to "$self_script"
  set environment variables of cfg to {"TMUX_MAIN_RESTORE_CHILD=1", "TMUX_MAIN_RESTORE_TARGET=$sib"}
  new tab in front window with configuration cfg
end tell
APPLESCRIPT
    if [[ $? -ne 0 ]]; then
      echo "WARNING: failed to create Ghostty tab for session '$sib'." >&2
    fi
  done
}

# --- If session exists, check for restore or normal attach ---
if "$TMUX_BIN" has-session -t "$SESSION_NAME" 2>/dev/null; then
  ATTACHED=$("$TMUX_BIN" list-clients -t "$SESSION_NAME" 2>/dev/null | wc -l | tr -d ' ')

  if [[ "$ATTACHED" -eq 0 ]]; then
    # Base session is detached — check for restore scenario
    SIBLINGS=$(_collect_siblings)

    if [[ -n "$SIBLINGS" ]]; then
      GROUP_CLIENTS=$(_group_attached_clients)

      if [[ "$GROUP_CLIENTS" -eq 0 ]]; then
        # Restore scenario: all sessions detached, siblings exist.
        # Spawn sibling tabs first (async), then attach base session (exec).
        _ghostty_restore_siblings "$SIBLINGS" || true
        sleep 0.5
      fi
    fi

    exec "$TMUX_BIN" attach-session -t "$SESSION_NAME"
  else
    # Base session already attached — create new sibling.
    # Use create-and-retry instead of check-then-create to avoid races
    # when Ghostty starts multiple launcher instances concurrently.
    N=2
    while true; do
      EXTRA="${SESSION_NAME}-${N}"
      if "$TMUX_BIN" new-session -d -s "$EXTRA" -c "$PROJECT_DIR" 2>/dev/null; then
        exec "$TMUX_BIN" attach-session -t "$EXTRA"
      fi
      ((N++))
    done
  fi
fi

# --- First launch: create session with agent panes ---
mkdir -p "$PROJECT_DIR"

if [[ ! -x "$CLAUDE_BIN" || ! -x "$CODEX_BIN" ]]; then
  exec "$TMUX_BIN" new-session -A -s "$SESSION_NAME" -c "$PROJECT_DIR"
fi

"$TMUX_BIN" new-session -d -s "$SESSION_NAME" -n agents -c "$PROJECT_DIR" "$CLAUDE_BIN"
"$TMUX_BIN" split-window -h -t "${SESSION_NAME}:agents" -c "$PROJECT_DIR" "$CODEX_BIN"
"$TMUX_BIN" select-layout -t "${SESSION_NAME}:agents" even-horizontal

CLAUDE_PANE="$("$TMUX_BIN" display-message -p -t "${SESSION_NAME}:agents.0" '#{pane_id}')"
CODEX_PANE="$("$TMUX_BIN" display-message -p -t "${SESSION_NAME}:agents.1" '#{pane_id}')"
REGISTERED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# --- Register metadata on each pane ---
_register_pane() {
  local pane="$1" role="$2" peer="$3"

  # Bridge label (for legacy compat and UX)
  if [[ -n "$TMUX_BRIDGE_BIN" && -x "$TMUX_BRIDGE_BIN" ]]; then
    "$TMUX_BRIDGE_BIN" name "$pane" "$role" >/dev/null 2>&1 || true
  fi

  # @name for pane-color.sh hooks
  "$TMUX_BIN" set -p -t "$pane" @name "$role"

  # Project-scoped metadata
  "$TMUX_BIN" set -p -t "$pane" @smux_role "$role"
  "$TMUX_BIN" set -p -t "$pane" @smux_project_id "$PROJECT_ID"
  "$TMUX_BIN" set -p -t "$pane" @smux_project_root "$PROJECT_ROOT"
  "$TMUX_BIN" set -p -t "$pane" @smux_peer_pane "$peer"
  "$TMUX_BIN" set -p -t "$pane" @smux_registered_at "$REGISTERED_AT"
}

_register_pane "$CLAUDE_PANE" "$AGENT_LEFT" "$CODEX_PANE"
_register_pane "$CODEX_PANE" "$AGENT_RIGHT" "$CLAUDE_PANE"

"$TMUX_BIN" select-pane -t "$CLAUDE_PANE" || true

exec "$TMUX_BIN" attach-session -t "$SESSION_NAME"
