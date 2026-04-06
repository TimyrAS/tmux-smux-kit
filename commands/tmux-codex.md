Open a new tmux pane to the right, launch `codex resume`, sync pane metadata, and apply agent colors.

Delegates to `smux-open-codex-pane.sh` from the tmux-smux-kit.

Steps:
1. Check if we're inside a tmux session (`$TMUX` set). If not, tell the user to run inside tmux.
2. Locate the kit. Resolution order:
   - `tooling/tmux-smux-kit/` under project root (vendored)
   - `SMUX_KIT_DIR` environment variable
   - `~/Projects/tmux-smux-kit/` (standalone clone)
3. Run the helper script with `--install-hooks` for persistent color switching:
   ```
   bash <kit>/scripts/smux-open-codex-pane.sh --install-hooks
   ```
4. Confirm to the user: Codex running, panes synced (claude=LEFT, codex=RIGHT), colors applied (orange/green).
