#!/usr/bin/env bash
# tmux-main-session.sh — Entrypoint for terminal emulators (Ghostty, iTerm, etc.).
#
# First window: creates session with claude (left) + codex (right) panes.
# Additional windows: creates independent numbered sessions (main-2, main-3, ...).
#
# All paths configurable via env vars with sensible defaults.
# Set as your terminal's startup command:
#   Ghostty: command = /path/to/tmux-main-session.sh
#   iTerm:   Login shell → Send text at start: /path/to/tmux-main-session.sh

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
PROJECT_DIR="${TMUX_MAIN_PROJECT_DIR:-$HOME/Projects/Cosmo clinic}"
AGENT_LEFT="${SMUX_AGENT_LEFT:-claude}"
AGENT_RIGHT="${SMUX_AGENT_RIGHT:-codex}"
CLAUDE_BIN="${TMUX_MAIN_CLAUDE_BIN:-$HOME/.local/bin/claude}"
CODEX_BIN="${TMUX_MAIN_CODEX_BIN:-$HOME/.local/bin/codex}"

# --- If session exists, check if already attached ---
if "$TMUX_BIN" has-session -t "$SESSION_NAME" 2>/dev/null; then
  ATTACHED=$("$TMUX_BIN" list-clients -t "$SESSION_NAME" 2>/dev/null | wc -l | tr -d ' ')
  if [[ "$ATTACHED" -eq 0 ]]; then
    exec "$TMUX_BIN" attach-session -t "$SESSION_NAME"
  else
    # Find next free session name: main-2, main-3, ...
    N=2
    while "$TMUX_BIN" has-session -t "${SESSION_NAME}-${N}" 2>/dev/null; do
      ((N++))
    done
    EXTRA="${SESSION_NAME}-${N}"
    "$TMUX_BIN" new-session -d -s "$EXTRA" -c "$PROJECT_DIR"
    exec "$TMUX_BIN" attach-session -t "$EXTRA"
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

# Label panes for tmux-bridge + pane-color.sh
if [[ -n "$TMUX_BRIDGE_BIN" && -x "$TMUX_BRIDGE_BIN" ]]; then
  "$TMUX_BRIDGE_BIN" name "$CLAUDE_PANE" "$AGENT_LEFT" >/dev/null 2>&1 || true
  "$TMUX_BRIDGE_BIN" name "$CODEX_PANE" "$AGENT_RIGHT" >/dev/null 2>&1 || true
fi

# Set @name for pane-color.sh hooks
"$TMUX_BIN" set -p -t "$CLAUDE_PANE" @name "$AGENT_LEFT"
"$TMUX_BIN" set -p -t "$CODEX_PANE" @name "$AGENT_RIGHT"

"$TMUX_BIN" select-pane -t "$CLAUDE_PANE" || true

exec "$TMUX_BIN" attach-session -t "$SESSION_NAME"
