# SMUX Agent-to-Agent Protocol

Cross-pane communication between AI agents (e.g., Claude Code and Codex) via `tmux-bridge`.

## Routing Model

### Primary Key: pane_id

Routing uses **pane_id** (`%N`) as the primary key. Labels (`claude`, `codex`) are human-readable aliases for UX and border formatting — they are **not** the source of truth for message routing.

### Project-Scoped Metadata

Each registered pane carries metadata set via `tmux set -p`:

| Field | Example | Purpose |
|-------|---------|---------|
| `@smux_role` | `claude` | Agent role within the pair |
| `@smux_project_id` | `my-app` | Short project identifier |
| `@smux_project_root` | `/Users/dev/my-app` | Absolute path (validation key) |
| `@smux_peer_pane` | `%5` | Paired agent's pane_id |
| `@smux_registered_at` | `2026-04-06T14:30:00Z` | UTC registration timestamp |
| `@name` | `claude` | Legacy compat (pane-color.sh) |

### Routing Contract

1. Role alias (`codex`) resolves to pane_id via `@smux_role` + `@smux_project_root` match
2. Before send: validate target's `@smux_project_root` matches sender's
3. On mismatch: **abort** (exit 4), do not send, suggest re-register
4. `@name` / bridge labels are kept for UX only — never used as routing source of truth

### Resolution Order

When resolving a role name to a pane_id:

```
1. Peer shortcut  — own @smux_peer_pane → check role + project match
2. Global scan    — list-panes -a → find @smux_role + @smux_project_root match (abort if >1)
3. Legacy bridge  — tmux-bridge resolve → abort if no @smux_* metadata (exit 5)
```

### Project Identity Discovery

```
1. SMUX_PROJECT_ID / SMUX_PROJECT_ROOT env vars (explicit override)
2. git rev-parse --show-toplevel → basename (auto-detect)
3. pwd → basename (fallback)
```

## Standard Labels

| Agent       | Role     |
|-------------|----------|
| Claude Code | `claude` |
| Codex       | `codex`  |

Labels are assigned at session bootstrap (see `scripts/smux-bootstrap.sh`).

## Core Command: `bash scripts/smux-send.sh`

The wrapper `scripts/smux-send.sh` handles the full send cycle with project validation and delivery verification:

`resolve target → validate project → read → message → read → Enter → post-send verify`

```bash
# Send to peer by role (project-validated)
bash scripts/smux-send.sh codex "please review src/auth.ts"

# Send to explicit pane (project-validated)
bash scripts/smux-send.sh %5 "hello"

# Send to explicit pane without validation (cross-project debug)
bash scripts/smux-send.sh --no-validate %5 "cross-project message"
```

### --no-validate Flag

- Only allowed for **explicit pane targets** (`%N` or `session:window.pane`)
- **Forbidden** for role aliases — role routing is always strict
- Prints WARNING to stderr when used

### Exit Codes

| Code | Meaning |
|------|---------|
| `0` | Delivered and verified |
| `1` | Usage error (--no-validate with role alias) |
| `2` | Message stuck in input (paste indicator) |
| `3` | Delivery unverifiable (pane snapshot unchanged) |
| `4` | Project mismatch — target belongs to different project |
| `5` | No pane found with requested role in current project (or label-only without metadata) |
| `6` | Ambiguous — multiple panes match role+project (use explicit pane target) |

## Communication Cycle

Every agent-to-agent exchange follows this strict cycle:

```
1. RESOLVE — find target pane_id via metadata
2. VALIDATE — confirm project_root matches
3. READ    — wrapper reads target pane
4. SEND    — wrapper sends message
5. WAIT    — wrapper confirms text landed
6. ENTER   — wrapper submits automatically
7. VERIFY  — wrapper confirms message left input
```

## Bash Relay Rule

If a local command must be executed by the other agent, use the relay wrapper:

```bash
bash scripts/smux-relay-command.sh codex bash scripts/foo.sh
bash scripts/smux-relay-command.sh codex pnpm test --filter web

# Cross-project relay (explicit pane only)
bash scripts/smux-relay-command.sh --no-validate %5 bash scripts/foo.sh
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
# Bootstrap (run once per tmux session per project, idempotent)
bash scripts/smux-bootstrap.sh

# Bootstrap with explicit panes
bash scripts/smux-bootstrap.sh %0 %1

# Bootstrap with explicit project
SMUX_PROJECT_ROOT=/path/to/project bash scripts/smux-bootstrap.sh %0 %1

# Discover panes
tmux-bridge list

# Check pane metadata
tmux show -pqv -t %0 @smux_role
tmux show -pqv -t %0 @smux_project_root
tmux show -pqv -t %0 @smux_peer_pane

# Send message to codex (project-validated)
bash scripts/smux-send.sh codex "ping: confirm you can read this"

# Relay a bash command to codex
bash scripts/smux-relay-command.sh codex bash scripts/foo.sh

# Read own pane
tmux-bridge read $(tmux-bridge id) 30
```

## Troubleshooting

```bash
# Diagnose connectivity
tmux-bridge doctor

# Check if metadata is set
tmux show -pqv -t %0 @smux_role
tmux show -pqv -t %0 @smux_project_root

# Re-register pair (resets all metadata)
bash scripts/smux-bootstrap.sh %0 %1

# Re-label if bridge labels were lost (metadata stays)
tmux-bridge name %0 claude
tmux-bridge name %1 codex
```

### Common Errors

| Error | Cause | Fix |
|-------|-------|-----|
| `project mismatch (exit 4)` | Target pane registered to different project | Re-run `smux-bootstrap.sh` in correct project dir |
| `no pane with role (exit 5)` | No metadata found for requested role+project | Run `smux-bootstrap.sh` to register pair |
| `label but no metadata (exit 5)` | Pane has bridge label but no @smux_* metadata | Run `smux-bootstrap.sh` to register pair |
| `ambiguous (exit 6)` | Multiple panes match role+project | Use explicit pane target (%N) or re-bootstrap |
| `--no-validate with role` | Tried --no-validate on role alias | Use explicit pane target (%N) with --no-validate |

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
| `select-pane -P` inside any `after-select-pane` hook | Infinite recursion -> tmux server crash |
| `select-pane` (any form) inside `run-shell` hooks triggered by pane events | Same recursion risk |
| Hardcoded `/private/tmp/tmux-501` in scripts | Non-portable; breaks on Linux and different UIDs |
| `run-shell` hooks that modify pane styling via `select-pane` | Fragile; safe alternative: `set -g` only |
| Using label as routing source of truth | Ambiguous in multi-project setups; use pane_id + metadata |

### tmux run-shell Environment Gotchas

`run-shell` and `run` execute commands in a minimal shell with a stripped `PATH`. This causes silent 127 errors.

| Gotcha | Symptom | Fix |
|--------|---------|-----|
| Minimal PATH (no `/opt/homebrew/bin`) | `tmux`, `bash`, `env` return 127 inside `run-shell` | Use absolute paths or `set-environment -g PATH` |
| `TMUX` is a reserved env var | Overwriting `TMUX=<path>` breaks all tmux subcommands | Name your variable `TMUX_BIN` |
| Tilde (`~`) not expanded | `run '~/.tmux/plugins/foo.sh'` -> file not found | Use absolute paths |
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

## Integration Policy

### Architectural Boundary

**Transport layer (smux) MUST NOT depend on application layer (plugins).**

The smux core (`smux-send.sh`, `smux-bootstrap.sh`, `smux-relay-command.sh`, `pane-color.sh`) provides agent-to-agent communication primitives. It has zero knowledge of:
- Claude Code plugins (openai-codex, superpowers, etc.)
- AI agent internals (review gates, plan loops, skill systems)
- Project-specific workflows (REVIEW_HANDOFF, PLAN_APPROVED, etc.)

### Optional Convenience Layer

`smux-open-codex-pane.sh` and `commands/tmux-codex.md` are **optional convenience wrappers** that combine core primitives into a one-command setup. They:
- Depend only on core smux scripts + tmux + bash
- Optionally launch codex if the binary is found (graceful degradation)
- Do NOT install tmux hooks by default (opt-in via `--install-hooks`)
- Do NOT import or require any Claude Code plugins at runtime

### Plugin Integration (external to kit)

Projects using smux alongside Claude Code plugins (e.g., `codex:rescue`, `codex:gpt-5-4-prompting`) should document their integration policy in project-level docs, not in the kit itself. The kit provides transport; the project defines workflow.
