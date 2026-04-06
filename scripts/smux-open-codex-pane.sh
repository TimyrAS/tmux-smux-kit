#!/usr/bin/env bash
# smux-open-codex-pane.sh — Split a new pane, launch codex, bootstrap metadata, apply colors.
#
# Default path: split + codex launch (if binary found) + bootstrap + pane-color once.
# Hooks are NOT installed by default — use --install-hooks or SMUX_INSTALL_HOOKS=1.
#
# Environment variables:
#   SMUX_CODEX_BIN         — path to codex binary (default: PATH lookup)
#   SMUX_CODEX_CMD         — command to run in new pane (default: "codex resume")
#   SMUX_INSTALL_HOOKS     — set to 1 to install tmux color-switching hooks
#   SMUX_AGENT_LEFT        — left pane role (default: claude)
#   SMUX_AGENT_RIGHT       — right pane role (default: codex)
#   SMUX_PROJECT_ROOT      — project root override
#
# Usage:
#   bash scripts/smux-open-codex-pane.sh                    # default
#   bash scripts/smux-open-codex-pane.sh --install-hooks    # with persistent hooks
#   SMUX_CODEX_BIN=/usr/local/bin/codex bash scripts/smux-open-codex-pane.sh

set -euo pipefail

# --- Resolve kit directory ---
KIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# --- Resolve binaries ---
# shellcheck source=smux-resolve-bins.sh
source "$KIT_DIR/scripts/smux-resolve-bins.sh"

# --- Parse flags ---
INSTALL_HOOKS="${SMUX_INSTALL_HOOKS:-0}"
for arg in "$@"; do
  case "$arg" in
    --install-hooks) INSTALL_HOOKS=1 ;;
    *) echo "Unknown flag: $arg" >&2; exit 1 ;;
  esac
done

# --- Check tmux session ---
if [[ -z "${TMUX:-}" ]]; then
  echo "ERROR: not inside a tmux session. Start tmux first." >&2
  exit 1
fi

# --- Resolve codex binary ---
CODEX_BIN="${SMUX_CODEX_BIN:-}"
if [[ -z "$CODEX_BIN" ]]; then
  CODEX_BIN=$(command -v codex 2>/dev/null) || true
  if [[ -z "$CODEX_BIN" ]]; then
    # Common fallback locations
    for loc in "$HOME/.local/bin/codex" /usr/local/bin/codex /opt/homebrew/bin/codex; do
      if [[ -x "$loc" ]]; then
        CODEX_BIN="$loc"
        break
      fi
    done
  fi
fi
# Build launch command from resolved absolute path (not bare "codex")
if [[ -n "${SMUX_CODEX_CMD:-}" ]]; then
  CODEX_CMD="$SMUX_CODEX_CMD"
elif [[ -n "$CODEX_BIN" ]]; then
  CODEX_CMD="$CODEX_BIN resume"
else
  CODEX_CMD=""
fi

# --- Capture current pane (Claude's pane) ---
CLAUDE_PANE=$($SMUX_TMUX display-message -p '#{pane_id}')

# --- Split pane to the right ---
$SMUX_TMUX split-window -h -d

# --- Capture new pane (Codex's pane) ---
CODEX_PANE=$($SMUX_TMUX list-panes -F '#{pane_id}' | grep -v "^${CLAUDE_PANE}$" | tail -1)

if [[ -z "$CODEX_PANE" ]]; then
  echo "ERROR: could not determine new pane ID after split." >&2
  exit 1
fi

# --- Launch codex (if resolved) ---
if [[ -n "$CODEX_CMD" ]]; then
  $SMUX_TMUX send-keys -t "$CODEX_PANE" "$CODEX_CMD" Enter
  echo "Launched '$CODEX_CMD' in $CODEX_PANE"
else
  echo "WARNING: codex binary not found — pane opened but codex not launched." >&2
  echo "  Set SMUX_CODEX_BIN or add codex to PATH." >&2
fi

# --- Bootstrap pane metadata ---
bash "$KIT_DIR/scripts/smux-bootstrap.sh" "$CLAUDE_PANE" "$CODEX_PANE"

# --- Apply pane colors (one-shot) ---
bash "$KIT_DIR/scripts/pane-color.sh"

# --- Install hooks (opt-in only) ---
if [[ "$INSTALL_HOOKS" == "1" ]]; then
  COLOR_SCRIPT="$KIT_DIR/scripts/pane-color.sh"
  # Resolve absolute bash path for tmux run-shell (minimal PATH environment)
  BASH_BIN=$(command -v bash 2>/dev/null || echo "/bin/bash")
  $SMUX_TMUX set-hook -g after-select-pane "run-shell \"$BASH_BIN '$COLOR_SCRIPT'\""
  $SMUX_TMUX set-hook -g after-select-window "run-shell \"$BASH_BIN '$COLOR_SCRIPT'\""
  echo "Hooks installed: after-select-pane, after-select-window -> pane-color.sh (bash=$BASH_BIN)"
else
  echo ""
  echo "To persist color switching, add hooks to ~/.tmux.conf or run with --install-hooks:"
  echo "  bash $KIT_DIR/scripts/smux-open-codex-pane.sh --install-hooks"
  echo "  # or see README.md -> Pane Coloring section"
fi

echo ""
echo "Done. claude=$CLAUDE_PANE  codex=$CODEX_PANE"
