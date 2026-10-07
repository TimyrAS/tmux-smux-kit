#!/usr/bin/env bash
# smux-send.sh — reliable agent-to-agent send with project-scoped routing.
# Resolves target via @smux_* metadata, validates project identity before send.
#
# Usage:
#   bash smux-send.sh <target-role> "<message>"
#   bash smux-send.sh codex "please review src/auth.ts"
#   bash smux-send.sh --no-validate %5 "cross-project debug message"
#
# --no-validate: skip project validation (only for explicit pane targets %N).
#   Not allowed for role aliases — role routing is always strict.

set -euo pipefail

# --- Parse flags ---
NO_VALIDATE=false
if [[ "${1:-}" == "--no-validate" ]]; then
  NO_VALIDATE=true
  shift
fi

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 [--no-validate] <target> <message>" >&2
  echo "  target: role name (codex, claude) or explicit pane (%N)" >&2
  exit 1
fi

# --- Resolve binaries (tmux, tmux-bridge) ---
KIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=smux-resolve-bins.sh
source "$KIT_DIR/scripts/smux-resolve-bins.sh"

TARGET="$1"
shift
MESSAGE="$*"

# --- Discover own project identity ---
SELF_PROJECT_ROOT="${SMUX_PROJECT_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"

# --- Helper: check if target is an explicit pane ID ---
_is_explicit_pane() {
  [[ "$1" =~ ^%[0-9]+$ ]] || [[ "$1" == *:* ]]
}

# --- Helper: read pane metadata ---
_pane_meta() {
  $SMUX_TMUX show -pqv -t "$1" "$2" 2>/dev/null || true
}

# --- Resolve target to pane_id ---
TARGET_PANE=""

if _is_explicit_pane "$TARGET"; then
  # Explicit pane target (%N or session:window.pane)
  TARGET_PANE="$TARGET"

  if [[ "$NO_VALIDATE" == true ]]; then
    echo "WARNING: --no-validate: skipping project validation for $TARGET_PANE" >&2
  else
    TARGET_PROJECT=$(_pane_meta "$TARGET_PANE" @smux_project_root)
    if [[ -n "$TARGET_PROJECT" && "$TARGET_PROJECT" != "$SELF_PROJECT_ROOT" ]]; then
      echo "ERROR: project mismatch (self=$(basename "$SELF_PROJECT_ROOT"), target=$(basename "$TARGET_PROJECT"))." >&2
      echo "  self_root:   $SELF_PROJECT_ROOT" >&2
      echo "  target_root: $TARGET_PROJECT" >&2
      echo "  Use --no-validate for explicit pane targets to override." >&2
      exit 4
    fi
  fi
else
  # Role-based target — strict validation, --no-validate forbidden
  if [[ "$NO_VALIDATE" == true ]]; then
    echo "ERROR: --no-validate is only allowed for explicit pane targets (%N), not role aliases." >&2
    exit 1
  fi

  TARGET_ROLE="$TARGET"

  # Strategy 1: peer pane shortcut (fast path)
  PEER_PANE=$(_pane_meta "$($SMUX_TMUX display-message -p '#{pane_id}' 2>/dev/null)" @smux_peer_pane)
  if [[ -n "$PEER_PANE" ]]; then
    PEER_ROLE=$(_pane_meta "$PEER_PANE" @smux_role)
    PEER_PROJECT=$(_pane_meta "$PEER_PANE" @smux_project_root)
    if [[ "$PEER_ROLE" == "$TARGET_ROLE" && "$PEER_PROJECT" == "$SELF_PROJECT_ROOT" ]]; then
      TARGET_PANE="$PEER_PANE"
    fi
  fi

  # Strategy 2: scan all panes for matching role + project (abort if ambiguous)
  if [[ -z "$TARGET_PANE" ]]; then
    CANDIDATES=""
    CANDIDATE_COUNT=0
    for pid in $($SMUX_TMUX list-panes -a -F '#{pane_id}'); do
      role=$(_pane_meta "$pid" @smux_role)
      proj=$(_pane_meta "$pid" @smux_project_root)
      if [[ "$role" == "$TARGET_ROLE" && "$proj" == "$SELF_PROJECT_ROOT" ]]; then
        CANDIDATES="${CANDIDATES:+$CANDIDATES }$pid"
        CANDIDATE_COUNT=$((CANDIDATE_COUNT + 1))
      fi
    done
    if [[ "$CANDIDATE_COUNT" -eq 1 ]]; then
      TARGET_PANE="$CANDIDATES"
    elif [[ "$CANDIDATE_COUNT" -gt 1 ]]; then
      echo "ERROR: $CANDIDATE_COUNT panes with role '$TARGET_ROLE' in project '$(basename "$SELF_PROJECT_ROOT")' — ambiguous." >&2
      echo "  Candidates: $CANDIDATES" >&2
      echo "  Use explicit pane target (%N) or re-bootstrap to fix peer linkage." >&2
      exit 6
    fi
  fi

  # Strategy 3: legacy bridge label — only if pane has matching metadata
  if [[ -z "$TARGET_PANE" ]]; then
    LEGACY_PANE=$($SMUX_TMUX_BRIDGE resolve "$TARGET_ROLE" 2>/dev/null || true)
    if [[ -n "$LEGACY_PANE" ]]; then
      LEGACY_PROJECT=$(_pane_meta "$LEGACY_PANE" @smux_project_root)
      if [[ -z "$LEGACY_PROJECT" ]]; then
        # No metadata — refuse to send. Label alone is not safe.
        echo "ERROR: target '$TARGET_ROLE' has a bridge label but no @smux_* metadata." >&2
        echo "  Label-only routing is unsafe in multi-project setups." >&2
        echo "  Run smux-bootstrap.sh to register the pair, or use explicit pane target (%N)." >&2
        exit 5
      elif [[ "$LEGACY_PROJECT" == "$SELF_PROJECT_ROOT" ]]; then
        TARGET_PANE="$LEGACY_PANE"
      fi
    fi
  fi

  if [[ -z "$TARGET_PANE" ]]; then
    echo "ERROR: no pane with role '$TARGET_ROLE' in project '$(basename "$SELF_PROJECT_ROOT")' ($SELF_PROJECT_ROOT)." >&2
    echo "  Run smux-bootstrap.sh to register the agent pair." >&2
    exit 5
  fi
fi

# --- Portable temp directory ---
TMP_ROOT="${SMUX_TMPDIR:-${TMPDIR:-/tmp}/smux-$(id -u)}"
mkdir -p "$TMP_ROOT"

TMP_BEFORE="$(mktemp "$TMP_ROOT/smux-send.before.XXXXXX")"
TMP_TYPED="$(mktemp "$TMP_ROOT/smux-send.typed.XXXXXX")"
TMP_AFTER="$(mktemp "$TMP_ROOT/smux-send.after.XXXXXX")"
cleanup() {
  rm -f "$TMP_BEFORE" "$TMP_TYPED" "$TMP_AFTER"
}
trap cleanup EXIT

# --- 5-step send cycle using resolved TARGET_PANE ---

# Step 1: snapshot before
$SMUX_TMUX_BRIDGE read "$TARGET_PANE" 40 >"$TMP_BEFORE" 2>/dev/null \
  || $SMUX_TMUX capture-pane -t "$TARGET_PANE" -p -S -40 >"$TMP_BEFORE"

# Step 2: type the message
$SMUX_TMUX_BRIDGE message "$TARGET_PANE" "$MESSAGE" 2>/dev/null \
  || $SMUX_TMUX send-keys -t "$TARGET_PANE" -l "$MESSAGE"

# Codex treats fast typed input as a paste burst and swallows an Enter that
# arrives too soon, leaving the message pending in its input box.
SUBMIT_DELAY="${SMUX_SUBMIT_DELAY:-0.8}"
VERIFY_DELAY="${SMUX_VERIFY_DELAY:-0.5}"

# Step 3: let the target render the typed text, then snapshot
sleep "$SUBMIT_DELAY"
$SMUX_TMUX_BRIDGE read "$TARGET_PANE" 40 >"$TMP_TYPED" 2>/dev/null \
  || $SMUX_TMUX capture-pane -t "$TARGET_PANE" -p -S -40 >"$TMP_TYPED"

# Step 4: submit
$SMUX_TMUX_BRIDGE keys "$TARGET_PANE" Enter 2>/dev/null \
  || $SMUX_TMUX send-keys -t "$TARGET_PANE" Enter
sleep "$VERIFY_DELAY"

# Step 5: verify — snapshot after submit
$SMUX_TMUX_BRIDGE read "$TARGET_PANE" 80 >"$TMP_AFTER" 2>/dev/null \
  || $SMUX_TMUX capture-pane -t "$TARGET_PANE" -p -S -80 >"$TMP_AFTER"

# Check 0: screen bottom unchanged since typing → Enter was swallowed; retry twice
for _ in 1 2; do
  diff -q <(tail -12 "$TMP_TYPED") <(tail -12 "$TMP_AFTER") >/dev/null 2>&1 || break
  sleep "$SUBMIT_DELAY"
  $SMUX_TMUX_BRIDGE keys "$TARGET_PANE" Enter 2>/dev/null \
    || $SMUX_TMUX send-keys -t "$TARGET_PANE" Enter
  sleep "$VERIFY_DELAY"
  $SMUX_TMUX_BRIDGE read "$TARGET_PANE" 80 >"$TMP_AFTER" 2>/dev/null \
    || $SMUX_TMUX capture-pane -t "$TARGET_PANE" -p -S -80 >"$TMP_AFTER"
done
if diff -q <(tail -12 "$TMP_TYPED") <(tail -12 "$TMP_AFTER") >/dev/null 2>&1; then
  echo "ERROR: Enter not accepted by $TARGET_PANE — message still pending in input" >&2
  exit 7
fi

# Check 1: tmux paste indicator still present → retry once
if tail -8 "$TMP_AFTER" | grep -q '\[Pasted text #[0-9]'; then
  $SMUX_TMUX_BRIDGE keys "$TARGET_PANE" Enter 2>/dev/null \
    || $SMUX_TMUX send-keys -t "$TARGET_PANE" Enter
  sleep "$VERIFY_DELAY"
  $SMUX_TMUX_BRIDGE read "$TARGET_PANE" 80 >"$TMP_AFTER" 2>/dev/null \
    || $SMUX_TMUX capture-pane -t "$TARGET_PANE" -p -S -80 >"$TMP_AFTER"
fi

# Check 2: paste indicator persists after retry
if tail -8 "$TMP_AFTER" | grep -q '\[Pasted text #[0-9]'; then
  echo "ERROR: message may still be waiting in input for $TARGET_PANE (paste indicator)" >&2
  exit 2
fi

# Check 3: pane snapshot unchanged — delivery unverifiable
if diff -q "$TMP_BEFORE" "$TMP_AFTER" >/dev/null 2>&1; then
  echo "ERROR: target pane snapshot unchanged after send — delivery unverifiable for $TARGET_PANE" >&2
  exit 3
fi

echo "smux-send: delivered to $TARGET_PANE (project=$(basename "$SELF_PROJECT_ROOT"))"
