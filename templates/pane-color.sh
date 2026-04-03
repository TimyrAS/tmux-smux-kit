#!/usr/bin/env bash
# OPTIONAL: Dynamic pane border + status bar color switching on focus.
#
# WARNING: This script is meant to be called from a tmux after-select-pane hook.
# It must ONLY use `set -g` commands. NEVER call `select-pane` from here —
# that triggers the hook again, causing infinite recursion and crashing tmux.
#
# To use: add these lines to ~/.tmux.conf (with absolute paths):
#   set-hook -g after-select-pane   'run-shell "/bin/bash /path/to/pane-color.sh"'
#   set-hook -g after-select-window 'run-shell "/bin/bash /path/to/pane-color.sh"'
#
# Customize AGENT_RIGHT, COLOR_LEFT, COLOR_RIGHT, BG_LEFT, BG_RIGHT below.

# --- Configuration ---
AGENT_RIGHT="codex"
COLOR_LEFT="#ff8c00"   # orange (Claude / left agent)
COLOR_RIGHT="#10a37f"  # green  (Codex / right agent)
BG_LEFT="#2e1a00"      # dark warm  (status bar when left agent focused)
BG_RIGHT="#0d2e23"     # dark green (status bar when right agent focused)

# --- IMPORTANT: use TMUX_BIN, not TMUX (TMUX is reserved by tmux itself) ---
TMUX_BIN="${SMUX_TMUX_BIN:-/opt/homebrew/bin/tmux}"

name=$($TMUX_BIN show -pqv @name 2>/dev/null || true)
if [ "$name" = "$AGENT_RIGHT" ]; then
  $TMUX_BIN set -g pane-active-border-style "fg=$COLOR_RIGHT"
  $TMUX_BIN set -g status-style "bg=$BG_RIGHT,fg=$COLOR_RIGHT"
else
  $TMUX_BIN set -g pane-active-border-style "fg=$COLOR_LEFT"
  $TMUX_BIN set -g status-style "bg=$BG_LEFT,fg=$COLOR_LEFT"
fi
