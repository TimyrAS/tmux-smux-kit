# tmux-smux-kit

Portable agent-to-agent communication kit for tmux-based AI workflows.
Drop this folder into any project to get reliable cross-pane messaging between two AI agents (e.g., Claude Code + Codex).

## Prerequisites & Installation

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
> Resolution order: env override (`SMUX_TMUX_BIN` / `SMUX_TMUX_BRIDGE_BIN`) → PATH → standard fallback locations (`~/.smux/bin/tmux-bridge`, `/opt/homebrew/bin/tmux`, `/usr/local/bin/tmux`).

### 3. bash (4.0+ recommended)

```bash
# macOS ships bash 3.2; scripts work with it but 5.x is recommended
brew install bash

# Verify
bash --version
```

### 4. Install the kit

```bash
# Copy the kit into your project
cp -r tooling/tmux-smux-kit /path/to/your-project/tooling/tmux-smux-kit

# Make scripts executable
chmod +x tooling/tmux-smux-kit/scripts/*.sh
```

## Configure

Agent names default to `claude` (left pane) and `codex` (right pane).
Override via environment variables:

```bash
export SMUX_AGENT_LEFT=claude
export SMUX_AGENT_RIGHT=codex
```

## Usage

### 1. Bootstrap (once per tmux session)

```bash
# Auto-detect panes by process name
bash tooling/tmux-smux-kit/scripts/smux-bootstrap.sh

# Or specify pane IDs explicitly
bash tooling/tmux-smux-kit/scripts/smux-bootstrap.sh %0 %1
```

### 2. Send a message

```bash
bash tooling/tmux-smux-kit/scripts/smux-send.sh codex "please review src/auth.ts"
```

Exit codes:
- `0` — delivered and verified
- `2` — message stuck in input (paste indicator)
- `3` — delivery unverifiable (pane snapshot unchanged)

### 3. Relay a shell command

```bash
bash tooling/tmux-smux-kit/scripts/smux-relay-command.sh codex pnpm test
```

Sends a structured `EXEC_RELAY_REQUEST` to the target agent.

## Safe Hook Pattern (optional)

To add dynamic border/status-bar colors when switching panes:

1. Copy `templates/pane-color.sh` to `~/.tmux/scripts/pane-color.sh`
2. Edit agent names and colors in the script
3. Add to `~/.tmux.conf`:

```
set-hook -g after-select-pane   'run-shell "/bin/bash /absolute/path/to/pane-color.sh"'
set-hook -g after-select-window 'run-shell "/bin/bash /absolute/path/to/pane-color.sh"'
```

Rules:
- Use **absolute paths** everywhere (tmux run-shell has minimal PATH)
- Use `TMUX_BIN`, never overwrite the `TMUX` variable (reserved by tmux)
- Only `set -g` commands in hook scripts. **Never `select-pane`** (causes infinite recursion)

See `templates/tmux.conf.snippet` for a static-only alternative that needs no hooks.

## Known Gotchas

| Gotcha | Symptom | Fix |
|--------|---------|-----|
| Minimal PATH in `run-shell` | `tmux`, `bash` return 127 | Use absolute paths; add `set-environment -g PATH` |
| `TMUX` is reserved | Overwriting breaks all tmux subcommands | Name your variable `TMUX_BIN` |
| Tilde (`~`) not expanded | `run '~/.tmux/foo.sh'` fails | Use `/Users/<user>/...` or `$HOME` in double quotes |
| Plugin scripts call `tmux` without path | Plugins fail with 127 | Add `set-environment -g PATH` before plugin `run` lines |
| `select-pane` in `after-select-pane` hook | Infinite recursion, tmux crash | Never use `select-pane` in pane-event hooks |
| Write tool resets `+x` | Scripts lose execute permission | Always `chmod +x` after editing with AI tools |

## Troubleshooting

```bash
# Check if labels are set
tmux-bridge list

# Re-label manually
tmux-bridge name %0 claude
tmux-bridge name %1 codex

# Diagnose connectivity
tmux-bridge doctor

# Test hook script (should print nothing on success)
/bin/bash ~/.tmux/scripts/pane-color.sh && echo OK

# Debug hook script
tmux run-shell "/bin/bash -x /absolute/path/to/pane-color.sh"
```

## Communication Protocol

Every send follows a strict 5-step cycle:

```
1. READ   — snapshot target pane before
2. SEND   — type message via tmux-bridge
3. WAIT   — confirm text landed in input
4. ENTER  — submit automatically
5. VERIFY — confirm message left input area
```

Relay commands wrap a structured `EXEC_RELAY_REQUEST` message around shell commands,
allowing one agent to ask the other to execute something on its side.
