# Dependencies

## Required

| Binary | Min version | Check | Install |
|--------|-------------|-------|---------|
| `tmux` | 3.2+ | `tmux -V` | `brew install tmux` / `apt install tmux` |
| `tmux-bridge` | any | `tmux-bridge` (prints usage) | Bash script from [smux toolkit](https://github.com/anthropics/smux); install to `~/.smux/bin/` and add to PATH |
| `bash` | 4.0+ | `bash --version` | macOS ships 3.2 at `/bin/bash`; `brew install bash` for 5.x |

## Notes

- **macOS `/bin/bash` is 3.2** (GPLv2 era). Scripts use `#!/usr/bin/env bash` so they pick up Homebrew bash if installed. All scripts are tested with both 3.2 and 5.x.
- **tmux-bridge** is auto-discovered by kit scripts. Resolution: `SMUX_TMUX_BRIDGE_BIN` env → PATH → `~/.smux/bin/tmux-bridge`. Adding to PATH is recommended but not required.
- **tmux server** must be running before bootstrap. Scripts do not start tmux themselves.

## Optional

| Binary | Purpose |
|--------|---------|
| `diff` | Used by `smux-send.sh` for delivery verification (standard on all POSIX systems) |
| `mktemp` | Used by `smux-send.sh` for temp files (standard on all POSIX systems) |

## Optional: Codex Integration

These are only needed if using `smux-open-codex-pane.sh` or the `/tmux-codex` Claude Code command.

| Binary | Min version | Check | Install |
|--------|-------------|-------|---------|
| `codex` | any | `codex --version` | `npm install -g @openai/codex` |
| `node` | 18.18+ | `node -v` | `brew install node` / `nvm install 18` |
| Claude Code | any | `claude --version` | [claude.ai/download](https://claude.ai/download) |

**Note:** The codex binary is auto-discovered by `smux-open-codex-pane.sh`. Resolution: `SMUX_CODEX_BIN` env → PATH → common locations (`~/.local/bin/codex`, `/usr/local/bin/codex`). If not found, the pane opens but codex is not launched — useful for manual setup.
