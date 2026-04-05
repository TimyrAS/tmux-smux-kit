#!/usr/bin/env bash
# pane-color.sh — Switch active border + status bar accent based on @name.
# Called by tmux hooks (after-select-pane, after-select-window, client-session-changed).
#
# Agent colors:
#   codex  → green (#10a37f)
#   claude → orange (#ff8c00)
#
# Safe: only `set -g`, no `select-pane` (see SMUX_PROTOCOL.md Forbidden Patterns).

# Resolve tmux binary
TMUX_BIN="${SMUX_TMUX_BIN:-}"
if [[ -z "$TMUX_BIN" ]]; then
  if command -v tmux >/dev/null 2>&1; then
    TMUX_BIN="$(command -v tmux)"
  elif [[ -x /opt/homebrew/bin/tmux ]]; then
    TMUX_BIN=/opt/homebrew/bin/tmux
  elif [[ -x /usr/local/bin/tmux ]]; then
    TMUX_BIN=/usr/local/bin/tmux
  else
    TMUX_BIN=tmux
  fi
fi

name=$($TMUX_BIN show -pqv @name 2>/dev/null || true)

if [[ "$name" == "codex" ]]; then
  $TMUX_BIN set -g pane-active-border-style 'fg=#10a37f'
  $TMUX_BIN set -g status-style 'bg=#0d2e23,fg=#10a37f'
elif [[ "$name" == "claude" ]]; then
  $TMUX_BIN set -g pane-active-border-style 'fg=#ff8c00'
  $TMUX_BIN set -g status-style 'bg=#2e1a00,fg=#ff8c00'
else
  # Neutral fallback for unlabeled/unknown panes (extra sessions, etc.)
  $TMUX_BIN set -g pane-active-border-style 'fg=#888888'
  $TMUX_BIN set -g status-style 'bg=#1e1e2e,fg=#cdd6f4'
fi
