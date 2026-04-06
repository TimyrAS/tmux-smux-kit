Open a new tmux pane to the right, launch `codex resume`, sync pane metadata, and apply agent colors.

Steps:
1. Check if we're inside a tmux session (`$TMUX` set). If not, tell the user to run inside tmux.
2. Capture current pane ID (this is Claude's pane):
   ```
   CLAUDE_PANE=$(tmux display-message -p '#{pane_id}')
   ```
3. Split the current window horizontally (new pane to the right):
   ```
   tmux split-window -h -d
   ```
4. Capture the new pane ID (this is Codex's pane):
   ```
   CODEX_PANE=$(tmux list-panes -F '#{pane_id}' | grep -v "$CLAUDE_PANE" | tail -1)
   ```
5. Send `codex resume` to the new pane:
   ```
   tmux send-keys -t "$CODEX_PANE" 'codex resume' Enter
   ```
6. Run smux-bootstrap with explicit pane targets:
   ```
   bash tooling/tmux-smux-kit/scripts/smux-bootstrap.sh "$CLAUDE_PANE" "$CODEX_PANE"
   ```
   If the kit is installed elsewhere, adjust the path accordingly.
7. Apply agent pane colors:
   ```
   bash tooling/tmux-smux-kit/scripts/pane-color.sh
   ```
8. Install tmux hooks for automatic color switching when panes change focus.
   Use the project's absolute path (from `git rev-parse --show-toplevel` or pwd):
   ```
   PROJECT_ROOT="$(git rev-parse --show-toplevel)"
   tmux set-hook -g after-select-pane "run-shell \"bash '$PROJECT_ROOT/tooling/tmux-smux-kit/scripts/pane-color.sh'\""
   tmux set-hook -g after-select-window "run-shell \"bash '$PROJECT_ROOT/tooling/tmux-smux-kit/scripts/pane-color.sh'\""
   ```
9. Confirm to the user: Codex running, panes synced (claude=LEFT, codex=RIGHT), colors applied (orange/green).
