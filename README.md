# tmux-smux-kit

Portable agent-to-agent communication kit for tmux-based AI workflows.
Clone this repo and get reliable cross-pane messaging between two AI agents (e.g., Claude Code + Codex).

**Safe routing:** messages are scoped to the project directory — even with mixed-project panes in a single tmux session, messages never leak between projects.

## Prerequisites

### 1. tmux (3.2+)

```bash
# macOS
brew install tmux

# Ubuntu/Debian
sudo apt install tmux

# Verify
tmux -V   # should print "tmux 3.2" or higher
```

### 2. tmux-bridge

`tmux-bridge` is a bash script that provides cross-pane communication primitives.

```bash
# Create install directory
mkdir -p ~/.smux/bin

# Download tmux-bridge (adjust URL to your source)
# Option A: copy from an existing project that has it
cp /path/to/smux/bin/tmux-bridge ~/.smux/bin/tmux-bridge

# Option B: if distributed as part of smux toolkit
# git clone https://github.com/<org>/smux.git ~/.smux

# Make executable
chmod +x ~/.smux/bin/tmux-bridge

# Optional: add to PATH (recommended but not required — kit scripts auto-discover)
echo 'export PATH="$HOME/.smux/bin:$PATH"' >> ~/.bashrc  # or ~/.zshrc

# Verify
tmux-bridge   # should print usage info
```

> **Note:** Kit scripts auto-discover `tmux` and `tmux-bridge` even without PATH setup.
> Resolution order: env override (`SMUX_TMUX_BIN` / `SMUX_TMUX_BRIDGE_BIN`) -> PATH -> standard fallback locations (`~/.smux/bin/tmux-bridge`, `/opt/homebrew/bin/tmux`, `/usr/local/bin/tmux`).

### 3. bash (4.0+ recommended)

```bash
# macOS ships bash 3.2; scripts work with it but 5.x is recommended
brew install bash

# Verify
bash --version
```

## Install

```bash
git clone <repo-url> /path/to/tmux-smux-kit
cd /path/to/tmux-smux-kit
chmod +x scripts/*.sh
```

## Sandbox access

If Claude/Codex runs inside a sandboxed environment, allow access to the tmux unix socket. For the default macOS tmux socket used by uid `501`, add this to sandbox settings:

```json
{
  "allowUnixSockets": ["/private/tmp/tmux-501"]
}
```

If your tmux socket is under a different uid/path, whitelist that exact socket directory instead.

## Configure

Agent names default to `claude` (left pane) and `codex` (right pane).
Override via environment variables:

```bash
export SMUX_AGENT_LEFT=claude
export SMUX_AGENT_RIGHT=codex
```

Project identity is auto-detected from git root or current directory.
Override explicitly:

```bash
export SMUX_PROJECT_ROOT=/path/to/project
export SMUX_PROJECT_ID=my-project
```

## Usage

### 0. Terminal entrypoint (optional)

Use `tmux-main-session.sh` as your terminal's startup command. It creates a tmux session with claude (left) + codex (right) panes, sets `@name` labels, bridge names, and project metadata automatically.

```bash
# Ghostty config:
command = /path/to/tmux-smux-kit/scripts/tmux-main-session.sh

# iTerm: Send text at start -> same path
```

Each additional terminal window gets an independent session (`main-2`, `main-3`, ...) instead of mirroring the first.

#### Tab restore (Ghostty)

When you close all Ghostty windows and reopen, the launcher detects that the session group (`main`, `main-2`, `main-3`, ...) is fully detached and restores each session as a separate Ghostty tab via AppleScript.

**How it works:**
1. Launcher starts in a new Ghostty tab
2. Detects base session + siblings exist with 0 attached clients
3. Spawns a Ghostty tab for each sibling via `osascript` (AppleScript `new tab` with `surface configuration`)
4. Each child tab runs the same launcher with `TMUX_MAIN_RESTORE_CHILD=1` — it only attaches to its target session, no further restore
5. Current tab attaches to the base session

**Requirements:** macOS, Ghostty running, `osascript` available. Without these, the launcher falls back to attaching the base session only (no error, just a warning).

**Limitations:**
- Restores all sessions as tabs in a single Ghostty window (original multi-window layout is not preserved)
- iTerm/Linux: restore is skipped (no Ghostty AppleScript), normal attach behavior

### 1. Bootstrap (once per tmux session per project)

```bash
# Explicit pane targets (recommended — always unambiguous)
bash scripts/smux-bootstrap.sh %0 %1

# With explicit project root
SMUX_PROJECT_ROOT=/path/to/project bash scripts/smux-bootstrap.sh %0 %1

# Auto-detect: finds exactly 2 panes whose CWD matches the project root.
# Aborts if 0, 1, or 3+ panes match — pass explicit targets in that case.
bash scripts/smux-bootstrap.sh
```

Bootstrap registers project-scoped metadata on each pane (`@smux_role`, `@smux_project_root`, `@smux_peer_pane`, etc.) and keeps legacy `@name` labels for UX compatibility. Idempotent — re-run is safe and re-checks peer linkage.

### 2. Send a message

```bash
bash scripts/smux-send.sh codex "please review src/auth.ts"
```

The target is resolved by role within the current project scope. If the target pane belongs to a different project, the send is **aborted** with exit code 4.

Exit codes:
- `0` — delivered and verified
- `1` — usage error (--no-validate with role alias)
- `2` — message stuck in input (paste indicator)
- `3` — delivery unverifiable (pane snapshot unchanged)
- `4` — project mismatch (target belongs to different project)
- `5` — no pane with requested role in current project (or label-only without metadata)
- `6` — ambiguous: multiple panes match role+project (use explicit pane target)

### 3. Relay a shell command

```bash
bash scripts/smux-relay-command.sh codex pnpm test
```

Sends a structured `EXEC_RELAY_REQUEST` to the target agent.

### 4. Cross-project send (explicit pane only)

For debugging or intentional cross-project communication, use `--no-validate` with an explicit pane ID:

```bash
bash scripts/smux-send.sh --no-validate %5 "cross-project debug message"
```

`--no-validate` is **only allowed for explicit pane targets** (`%N`). It is forbidden for role aliases — role routing is always project-strict.

### 5. Claude/Codex sync prompt

Use this prompt when one agent needs to quickly synchronize the other before implementation, review, or recovery after a broken session:

```text
STATUS_SYNC

repo: /absolute/path/to/repo
session_group: main/main-*
current_role: claude|codex
task: <one-line task summary>
current_state:
- what is already done
- what is currently broken / blocked
- what must not be changed

requested_action:
- refine plan | implement | review | verify | resume

constraints:
- project root must match before send
- use explicit pane target if validation is disabled
- do not change files outside declared scope

reply_format:
- PLAN_DRAFT vN | PLAN_APPROVED | REVIEW_HANDOFF | APPROVED | CHANGES_REQUESTED
```

Recommended use: keep the sync message short, include the exact repo path, and always state the expected reply format.

## Pane Metadata

Bootstrap sets the following metadata on each pane via `tmux set -p`:

| Field | Example | Purpose |
|-------|---------|---------|
| `@smux_role` | `claude` | Agent role |
| `@smux_project_id` | `my-app` | Short project name |
| `@smux_project_root` | `/Users/dev/my-app` | Absolute path (validation key) |
| `@smux_peer_pane` | `%5` | Paired agent's pane_id |
| `@smux_registered_at` | `2026-04-06T14:30:00Z` | Registration timestamp |
| `@name` | `claude` | Legacy compat for pane-color.sh |

Inspect metadata:

```bash
tmux show -pqv -t %0 @smux_role
tmux show -pqv -t %0 @smux_project_root
tmux show -pqv -t %0 @smux_peer_pane
```

## Pane Coloring (optional)

Dynamic border + status bar color per agent (codex = green, claude = orange).
Unlabeled panes get a neutral gray fallback.

The bootstrap script automatically sets `@name` on each pane, which `pane-color.sh` reads.

### Setup

1. Add hooks to `~/.tmux.conf` (replace path with your absolute kit location — tmux.conf does not support shell variables):

```
set-hook -g after-select-pane   'run-shell "/bin/bash /FULL/PATH/TO/tmux-smux-kit/scripts/pane-color.sh"'
set-hook -g after-select-window 'run-shell "/bin/bash /FULL/PATH/TO/tmux-smux-kit/scripts/pane-color.sh"'
set-hook -g client-session-changed 'run-shell "/bin/bash /FULL/PATH/TO/tmux-smux-kit/scripts/pane-color.sh"'
```

2. See `tmux.conf.example` for full border/status-bar config.

### Rules
- Use **absolute paths** everywhere (tmux run-shell has minimal PATH)
- Use `TMUX_BIN` or `SMUX_TMUX_BIN`, never overwrite the `TMUX` variable (reserved by tmux)
- Only `set -g` commands in hook scripts. **Never `select-pane`** (causes infinite recursion)
- Bootstrap sets `@name` automatically; manual: `tmux set -p -t %0 @name claude`

## Known Gotchas

| Gotcha | Symptom | Fix |
|--------|---------|-----|
| Minimal PATH in `run-shell` | `tmux`, `bash` return 127 | Use absolute paths; add `set-environment -g PATH` |
| `TMUX` is reserved | Overwriting breaks all tmux subcommands | Name your variable `TMUX_BIN` |
| Tilde (`~`) not expanded | `run '~/.tmux/foo.sh'` fails | Use `/Users/<user>/...` or `$HOME` in double quotes |
| Plugin scripts call `tmux` without path | Plugins fail with 127 | Add `set-environment -g PATH` before plugin `run` lines |
| `select-pane` in `after-select-pane` hook | Infinite recursion, tmux crash | Never use `select-pane` in pane-event hooks |
| Write tool resets `+x` | Scripts lose execute permission | Always `chmod +x` after editing with AI tools |
| Global labels conflict | Message sent to wrong project | Use `smux-bootstrap.sh` per project; routing validates `@smux_project_root` |
| Label-only pane (no metadata) | Send refused (exit 5) | Run `smux-bootstrap.sh` — label alone is not safe for routing |
| Duplicate role in same project | Send refused (exit 6) | Use explicit pane target (%N) or re-bootstrap correct pair |

## Troubleshooting

```bash
# Check if metadata is set
tmux show -pqv -t %0 @smux_role
tmux show -pqv -t %0 @smux_project_root

# Check if labels are set
tmux-bridge list

# Re-register pair (resets all metadata)
bash scripts/smux-bootstrap.sh %0 %1

# Re-label manually (bridge label only, not metadata)
tmux-bridge name %0 claude
tmux-bridge name %1 codex

# Diagnose connectivity
tmux-bridge doctor

# Test hook script (should print nothing on success)
/bin/bash /FULL/PATH/TO/tmux-smux-kit/scripts/pane-color.sh && echo OK

# Debug hook script
tmux run-shell "/bin/bash -x /FULL/PATH/TO/tmux-smux-kit/scripts/pane-color.sh"
```

## One-Command Codex Setup

Split a pane, launch codex, bootstrap metadata, and apply colors — all in one command:

```bash
bash scripts/smux-open-codex-pane.sh
```

What it does:
1. Splits a new pane to the right
2. Launches `codex resume` (if codex binary is found; skips gracefully otherwise)
3. Runs `smux-bootstrap.sh` to register pane metadata (roles, peer linkage, project context)
4. Applies `pane-color.sh` once (claude = orange, codex = green)

To also install persistent tmux hooks for automatic color switching:

```bash
bash scripts/smux-open-codex-pane.sh --install-hooks
# or: SMUX_INSTALL_HOOKS=1 bash scripts/smux-open-codex-pane.sh
```

Environment variables:
- `SMUX_CODEX_BIN` — path to codex binary (default: PATH lookup)
- `SMUX_CODEX_CMD` — command to run in new pane (default: `codex resume`)
- `SMUX_INSTALL_HOOKS` — set to `1` to install color-switching hooks

### Claude Code Slash Command

The kit includes a ready-to-use `/tmux-codex` command for Claude Code.

**Install:** Copy `commands/tmux-codex.md` to `~/.claude/commands/tmux-codex.md`.

**What it does:** `/tmux-codex` in Claude Code delegates to `smux-open-codex-pane.sh` with `--install-hooks`.

## Communication Protocol

Every send follows a strict 7-step cycle:

```
1. RESOLVE — find target pane_id via @smux_* metadata
2. VALIDATE — confirm project_root matches sender's
3. READ    — snapshot target pane before
4. SEND    — type message via tmux-bridge
5. WAIT    — confirm text landed in input
6. ENTER   — submit automatically
7. VERIFY  — confirm message left input area
```

Relay commands wrap a structured `EXEC_RELAY_REQUEST` message around shell commands,
allowing one agent to ask the other to execute something on its side.

See [docs/PROTOCOL.md](docs/PROTOCOL.md) for full protocol reference, routing model, recovery notes, and forbidden patterns.
