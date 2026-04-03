#!/usr/bin/env bash
# smux-resolve-bins.sh — resolve tmux and tmux-bridge binaries.
# Source this file from other kit scripts. It exports SMUX_TMUX and SMUX_TMUX_BRIDGE.
#
# Resolution order per binary:
#   1. Explicit env override (SMUX_TMUX_BIN / SMUX_TMUX_BRIDGE_BIN)
#   2. PATH lookup (command -v)
#   3. Standard fallback locations

_resolve_bin() {
  local env_override="$1"
  local cmd_name="$2"
  shift 2
  # fallback locations passed as remaining args

  # 1. Explicit env override
  if [[ -n "$env_override" && -x "$env_override" ]]; then
    echo "$env_override"
    return 0
  fi

  # 2. PATH lookup
  local found
  found=$(command -v "$cmd_name" 2>/dev/null) && { echo "$found"; return 0; }

  # 3. Fallback locations
  local loc
  for loc in "$@"; do
    if [[ -x "$loc" ]]; then
      echo "$loc"
      return 0
    fi
  done

  return 1
}

SMUX_TMUX=$(_resolve_bin "${SMUX_TMUX_BIN:-}" tmux \
  /opt/homebrew/bin/tmux \
  /usr/local/bin/tmux \
  /usr/bin/tmux) || {
  echo "ERROR: tmux not found. Set SMUX_TMUX_BIN or add tmux to PATH." >&2
  exit 127
}

SMUX_TMUX_BRIDGE=$(_resolve_bin "${SMUX_TMUX_BRIDGE_BIN:-}" tmux-bridge \
  "$HOME/.smux/bin/tmux-bridge" \
  /usr/local/bin/tmux-bridge) || {
  echo "ERROR: tmux-bridge not found. Set SMUX_TMUX_BRIDGE_BIN or add tmux-bridge to PATH." >&2
  exit 127
}

# Augment PATH so that tmux-bridge (which calls tmux internally) can find it
_tmux_dir=$(dirname "$SMUX_TMUX")
_bridge_dir=$(dirname "$SMUX_TMUX_BRIDGE")
case ":$PATH:" in
  *":$_tmux_dir:"*) ;;
  *) PATH="$_tmux_dir:$PATH" ;;
esac
case ":$PATH:" in
  *":$_bridge_dir:"*) ;;
  *) PATH="$_bridge_dir:$PATH" ;;
esac
unset _tmux_dir _bridge_dir

export SMUX_TMUX SMUX_TMUX_BRIDGE PATH
