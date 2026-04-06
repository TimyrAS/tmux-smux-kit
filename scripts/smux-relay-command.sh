#!/usr/bin/env bash
# smux-relay-command.sh — relay a shell command to another agent via smux.
# Inherits project-scoped routing from smux-send.sh.
#
# Usage:
#   bash smux-relay-command.sh codex bash scripts/foo.sh
#   bash smux-relay-command.sh codex pnpm test
#   bash smux-relay-command.sh --no-validate %5 bash scripts/foo.sh

set -euo pipefail

# --- Parse flags ---
SEND_FLAGS=()
if [[ "${1:-}" == "--no-validate" ]]; then
  SEND_FLAGS+=("--no-validate")
  shift
fi

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 [--no-validate] <target> <command> [args...]" >&2
  exit 1
fi

# Resolve kit directory so the script finds smux-send.sh in the same bundle
KIT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

TARGET="$1"
shift

CMD_ESCAPED="$(printf '%q ' "$@")"
CMD_ESCAPED="${CMD_ESCAPED% }"
CWD="$PWD"

MESSAGE=$(
  cat <<EOF
EXEC_RELAY_REQUEST
kind: bash
cwd: $CWD
command: $CMD_ESCAPED
expectation: execute on your side and reply with EXEC_RELAY_RESULT
EOF
)

bash "$KIT_DIR/scripts/smux-send.sh" "${SEND_FLAGS[@]}" "$TARGET" "$MESSAGE"
