#!/usr/bin/env bash
# smux-bootstrap.sh — Register agent panes with project-scoped metadata.
# Safe baseline: labels + metadata + verify. No select-pane -P, no tmux hooks.
# Idempotent — safe to re-run; skips panes already registered correctly.
#
# Metadata set on each pane:
#   @smux_role          — agent role (claude, codex)
#   @smux_project_id    — short project identifier (basename of project root)
#   @smux_project_root  — absolute path to project root
#   @smux_peer_pane     — pane_id of the paired agent
#   @smux_registered_at — UTC timestamp of registration
#   @name               — kept for backward compat (pane-color.sh)
#
# Agent names are configurable:
#   SMUX_AGENT_LEFT=claude SMUX_AGENT_RIGHT=codex ./smux-bootstrap.sh
#
# Project identity is configurable:
#   SMUX_PROJECT_ROOT=/path/to/project SMUX_PROJECT_ID=myproject ./smux-bootstrap.sh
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

# --- Discover project identity ---
PROJECT_ROOT="${SMUX_PROJECT_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
PROJECT_ID="${SMUX_PROJECT_ID:-$(basename "$PROJECT_ROOT")}"
REGISTERED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# --- Resolve pane targets ---
if [[ $# -ge 2 ]]; then
  LEFT_PANE="$1"
  RIGHT_PANE="$2"
else
  # Auto-detect: find panes whose CWD matches PROJECT_ROOT.
  # Abort if ambiguous (>1 candidate per role) — explicit pane args required.
  _find_panes_by_cwd() {
    local matches=""
    local count=0
    for pid in $($SMUX_TMUX list-panes -a -F '#{pane_id}'); do
      local pane_cwd
      pane_cwd=$($SMUX_TMUX display-message -p -t "$pid" '#{pane_current_path}' 2>/dev/null || true)
      if [[ "$pane_cwd" == "$PROJECT_ROOT" || "$pane_cwd" == "$PROJECT_ROOT/"* ]]; then
        matches="${matches:+$matches }$pid"
        count=$((count + 1))
      fi
    done
    echo "$count $matches"
  }

  CWD_RESULT=$(_find_panes_by_cwd)
  CWD_COUNT="${CWD_RESULT%% *}"
  CWD_PANES="${CWD_RESULT#* }"

  if [[ "$CWD_COUNT" -eq 0 ]]; then
    echo "ERROR: no panes found with CWD matching project root '$PROJECT_ROOT'." >&2
    echo "  Pass pane targets explicitly: $0 <left-pane> <right-pane>" >&2
    exit 1
  elif [[ "$CWD_COUNT" -eq 2 ]]; then
    LEFT_PANE="${CWD_PANES%% *}"
    RIGHT_PANE="${CWD_PANES##* }"
  elif [[ "$CWD_COUNT" -eq 1 ]]; then
    echo "ERROR: only 1 pane found in project '$PROJECT_ROOT' ($CWD_PANES). Need exactly 2." >&2
    echo "  Pass pane targets explicitly: $0 <left-pane> <right-pane>" >&2
    exit 1
  else
    echo "ERROR: $CWD_COUNT panes found in project '$PROJECT_ROOT' — ambiguous." >&2
    echo "  Panes: $CWD_PANES" >&2
    echo "  Pass pane targets explicitly: $0 <left-pane> <right-pane>" >&2
    exit 1
  fi
fi

# --- Idempotency guard: skip if metadata already correct ---
_pane_meta() {
  $SMUX_TMUX show -pqv -t "$1" "$2" 2>/dev/null || true
}

LEFT_ROLE_CUR=$(_pane_meta "$LEFT_PANE" @smux_role)
LEFT_PROJ_CUR=$(_pane_meta "$LEFT_PANE" @smux_project_root)
LEFT_PEER_CUR=$(_pane_meta "$LEFT_PANE" @smux_peer_pane)
RIGHT_ROLE_CUR=$(_pane_meta "$RIGHT_PANE" @smux_role)
RIGHT_PROJ_CUR=$(_pane_meta "$RIGHT_PANE" @smux_project_root)
RIGHT_PEER_CUR=$(_pane_meta "$RIGHT_PANE" @smux_peer_pane)

if [[ "$LEFT_ROLE_CUR" == "$AGENT_LEFT" && "$LEFT_PROJ_CUR" == "$PROJECT_ROOT" \
   && "$LEFT_PEER_CUR" == "$RIGHT_PANE" \
   && "$RIGHT_ROLE_CUR" == "$AGENT_RIGHT" && "$RIGHT_PROJ_CUR" == "$PROJECT_ROOT" \
   && "$RIGHT_PEER_CUR" == "$LEFT_PANE" ]]; then
  echo "Metadata already set correctly (incl. peer linkage) — nothing to do."
  echo "  project: $PROJECT_ID ($PROJECT_ROOT)"
  echo "  $AGENT_LEFT=$LEFT_PANE (peer=$RIGHT_PANE)  $AGENT_RIGHT=$RIGHT_PANE (peer=$LEFT_PANE)"
  exit 0
fi

# --- Apply metadata ---
_register_pane() {
  local pane="$1" role="$2" peer="$3"

  # Bridge label (for legacy compat and UX)
  $SMUX_TMUX_BRIDGE name "$pane" "$role" 2>/dev/null || true
  $SMUX_TMUX set -p -t "$pane" @name "$role"

  # Project-scoped metadata
  $SMUX_TMUX set -p -t "$pane" @smux_role "$role"
  $SMUX_TMUX set -p -t "$pane" @smux_project_id "$PROJECT_ID"
  $SMUX_TMUX set -p -t "$pane" @smux_project_root "$PROJECT_ROOT"
  $SMUX_TMUX set -p -t "$pane" @smux_peer_pane "$peer"
  $SMUX_TMUX set -p -t "$pane" @smux_registered_at "$REGISTERED_AT"

  echo "Registered $pane -> $role (project=$PROJECT_ID, peer=$peer)"
}

_register_pane "$LEFT_PANE" "$AGENT_LEFT" "$RIGHT_PANE"
_register_pane "$RIGHT_PANE" "$AGENT_RIGHT" "$LEFT_PANE"

# --- Verify ---
echo ""
echo "Verification:"
echo "  project: $PROJECT_ID ($PROJECT_ROOT)"
echo "  $AGENT_LEFT=$LEFT_PANE  $AGENT_RIGHT=$RIGHT_PANE"
echo "  registered_at: $REGISTERED_AT"
$SMUX_TMUX_BRIDGE list | grep -E "($AGENT_LEFT|$AGENT_RIGHT|TARGET)" || true

echo ""
echo "Bootstrap complete. Agents can now communicate via project-scoped routing."
echo "  bash $KIT_DIR/scripts/smux-send.sh $AGENT_RIGHT \"hello from $AGENT_LEFT\""
echo "  bash $KIT_DIR/scripts/smux-relay-command.sh $AGENT_RIGHT echo hello"
