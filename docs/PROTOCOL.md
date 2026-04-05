# SMUX Agent-to-Agent Protocol

Cross-pane communication between AI agents (e.g., Claude Code and Codex) via `tmux-bridge`.

## Standard Labels

| Agent       | Label    |
|-------------|----------|
| Claude Code | `claude` |
| Codex       | `codex`  |

Labels are assigned at session bootstrap (see `scripts/smux-bootstrap.sh`).
Never use hardcoded pane IDs (`%N`) in persistent docs or instructions — always resolve by label.

## Core Command: `bash scripts/smux-send.sh`

The wrapper `scripts/smux-send.sh` handles the full send cycle with verification:

`read -> message -> read -> Enter -> post-send verify`

This eliminates the common failure where text is pasted into the target pane but Enter is never sent.

The wrapper writes temp files to `SMUX_TMPDIR` or `${TMPDIR}/smux-$(id -u)` by default.
Portable: works on macOS and Linux without hardcoded paths.

```bash
bash scripts/smux-send.sh codex "please review src/auth.ts"
```

## Communication Cycle

Every agent-to-agent exchange follows this strict cycle:

```
1. READ   — wrapper reads target pane
2. SEND   — wrapper sends tmux-bridge message
3. WAIT   — wrapper confirms text landed
4. ENTER  — wrapper submits automatically
5. VERIFY — wrapper confirms message left input
```

## Bash Relay Rule

If a local command must be executed by the other agent, use the relay wrapper:

```bash
bash scripts/smux-relay-command.sh codex bash scripts/foo.sh
bash scripts/smux-relay-command.sh codex pnpm test --filter web
```

The wrapper sends a structured message:

```text
EXEC_RELAY_REQUEST
kind: bash
cwd: /path/to/repo
command: bash scripts/foo.sh
expectation: execute on your side and reply with EXEC_RELAY_RESULT
```

### Read-Guard Rule

**Always read before sending.** Never blindly fire a message into a pane — the target agent may be mid-task.

### Response Model

Responses arrive in the **sender's own pane**, not the target's.
Do NOT poll the target pane for a reply — watch your own pane instead.

## Quick Reference

```bash
# Bootstrap (run once per tmux session, idempotent)
bash scripts/smux-bootstrap.sh

# Discover panes
tmux-bridge list

# Resolve label to target
tmux-bridge resolve codex

# Read last 30 lines from codex pane
tmux-bridge read codex 30

# Send message to codex
bash scripts/smux-send.sh codex "ping: confirm you can read this"

# Relay a bash command to codex
bash scripts/smux-relay-command.sh codex bash scripts/foo.sh

# Send special keys
tmux-bridge keys codex Enter

# Read own pane
tmux-bridge read $(tmux-bridge id) 30
```

## Troubleshooting

```bash
# Diagnose connectivity
tmux-bridge doctor

# Re-label if labels were lost
tmux-bridge name <target> claude
tmux-bridge name <target> codex
```

## Canonical Safe Baseline (tmux.conf)

Dynamic styling is handled through `pane-border-format` inline conditionals:

```
set -g pane-border-format " #{?#{==:#{@name},codex},#[fg=#10a37f]...} "
```

`run-shell` hooks are allowed **only** for `set -g` operations (border style, status style).
Hooks must **never** call `select-pane` — see Forbidden Patterns below.

## Recovery Notes

### Forbidden Patterns

These patterns are **permanently banned** from smux/tmux configuration:

| Pattern | Why |
|---------|-----|
| `select-pane -P` inside any `after-select-pane` hook | Infinite recursion → tmux server crash |
| `select-pane` (any form) inside `run-shell` hooks triggered by pane events | Same recursion risk |
| Hardcoded `/private/tmp/tmux-501` in scripts | Non-portable; breaks on Linux and different UIDs |
| `run-shell` hooks that modify pane styling via `select-pane` | Fragile; safe alternative: `set -g` only |

### tmux run-shell Environment Gotchas

`run-shell` and `run` execute commands in a minimal shell with a stripped `PATH`. This causes silent 127 errors.

| Gotcha | Symptom | Fix |
|--------|---------|-----|
| Minimal PATH (no `/opt/homebrew/bin`) | `tmux`, `bash`, `env` return 127 inside `run-shell` | Use absolute paths or `set-environment -g PATH` |
| `TMUX` is a reserved env var | Overwriting `TMUX=<path>` breaks all tmux subcommands | Name your variable `TMUX_BIN` |
| Tilde (`~`) not expanded | `run '~/.tmux/plugins/foo.sh'` → file not found | Use absolute paths |
| Plugin scripts call `tmux` without full path | Plugins fail with 127 | Add `set-environment -g PATH` before `run` lines |
| `run-shell` swallows stderr | Script fails silently | Test with `/bin/bash -x <script>` via `tmux run-shell` |

### Safe Hook Pattern

```bash
# scripts/pane-color.sh — uses SMUX_TMUX_BIN or TMUX_BIN, never TMUX
TMUX_BIN="${SMUX_TMUX_BIN:-/opt/homebrew/bin/tmux}"
name=$($TMUX_BIN show -pqv @name 2>/dev/null || true)
# only `set -g` commands — never `select-pane`
if [[ "$name" == "codex" ]]; then
  $TMUX_BIN set -g pane-active-border-style 'fg=#10a37f'
elif [[ "$name" == "claude" ]]; then
  $TMUX_BIN set -g pane-active-border-style 'fg=#ff8c00'
else
  $TMUX_BIN set -g pane-active-border-style 'fg=#888888'
fi
```

### Verify Checklist (post-edit)

After any edit to scripts:

1. `ls -la <script>` — confirm `+x` is present
2. `bash -n <script>` — syntax check
3. `tmux new-session -d -s test && tmux kill-session -t test` — tmux starts cleanly
4. If edited via AI tool Write: **always re-apply `chmod +x`** (Write tool resets permissions)
