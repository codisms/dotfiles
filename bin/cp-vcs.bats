#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/cp-vcs"
  export COLOR_MODE="off"

  mkdir -p "$BATS_TEST_TMPDIR/home"
  export HOME
  HOME=$(realpath "$BATS_TEST_TMPDIR/home")
  export XDG_CONFIG_HOME="$HOME/.config"
  mkdir -p "$XDG_CONFIG_HOME/git" "$XDG_CONFIG_HOME/fd" "$XDG_CONFIG_HOME/ripgrep"

  # Global gitignore rule
  printf '*.global-ignored\n' > "$XDG_CONFIG_HOME/git/ignore"

  # Global fd ignore & ripgrep config that cp-vcs must ignore
  printf 'keep-despite-fd-ignore.txt\n' > "$XDG_CONFIG_HOME/fd/ignore"
  printf -- '--follow\n' > "$XDG_CONFIG_HOME/ripgrep/ripgreprc"
  export RIPGREP_CONFIG_PATH="$XDG_CONFIG_HOME/ripgrep/ripgreprc"

  SRC="$BATS_TEST_TMPDIR/src"
  DEST="$BATS_TEST_TMPDIR/dest"
  mkdir -p "$SRC/sub" "$SRC/empty-dir" "$SRC/ignored-dir"

  # Initialize git repo so .git/ exists and is copied by default
  git -C "$SRC" init -q -b main

  printf '*.log\nignored-dir/\n.env\n.env.*\n' > "$SRC/.gitignore"
  printf 'tracked\n' > "$SRC/app.sh"
  printf 'sub-file\n' > "$SRC/sub/lib.sh"
  printf 'fd-ignored-only\n' > "$SRC/keep-despite-fd-ignore.txt"
  printf 'local-ignored\n' > "$SRC/debug.log"
  printf 'global-ignored\n' > "$SRC/notes.global-ignored"
  printf 'secret=1\n' > "$SRC/.env"
  printf 'secret=2\n' > "$SRC/.env.local"
  printf 'dir-secret=3\n' > "$SRC/ignored-dir/nested.txt"
}

@test "copies tracked files, dotfiles, .git, and empty dirs while honoring .gitignore and global gitignore" {
  run "$SCRIPT" "$SRC" "$DEST"
  [ "$status" -eq 0 ]

  [ -f "$DEST/app.sh" ]
  [ -f "$DEST/sub/lib.sh" ]
  [ -f "$DEST/.gitignore" ]
  [ -d "$DEST/.git" ]
  [ -f "$DEST/.git/HEAD" ]
  [ -d "$DEST/empty-dir" ]
  [ -f "$DEST/keep-despite-fd-ignore.txt" ]

  # Ignored files and directories are excluded
  [ ! -e "$DEST/debug.log" ]
  [ ! -e "$DEST/notes.global-ignored" ]
  [ ! -e "$DEST/.env" ]
  [ ! -e "$DEST/.env.local" ]
  [ ! -e "$DEST/ignored-dir" ]
}

@test "--include force-includes ignored files and directories while --exclude filters out matches" {
  run "$SCRIPT" --include '.env' --include '.env.*' --include 'ignored-dir' --exclude 'sub/**' --exclude 'sub' "$SRC" "$DEST"
  [ "$status" -eq 0 ]

  [ -f "$DEST/.env" ]
  [ -f "$DEST/.env.local" ]
  [ -f "$DEST/ignored-dir/nested.txt" ]
  [ ! -e "$DEST/debug.log" ]
  [ ! -e "$DEST/sub/lib.sh" ]
}

@test "--sync deletes extraneous files and directories in destination" {
  run "$SCRIPT" "$SRC" "$DEST"
  [ "$status" -eq 0 ]

  # Create stale file and stale directory in DEST
  mkdir -p "$DEST/stale-dir"
  printf 'stale\n' > "$DEST/stale-file.txt"
  printf 'stale-nested\n' > "$DEST/stale-dir/old.txt"

  run "$SCRIPT" --sync "$SRC" "$DEST"
  [ "$status" -eq 0 ]

  [ ! -e "$DEST/stale-file.txt" ]
  [ ! -e "$DEST/stale-dir" ]
  [ -f "$DEST/app.sh" ]
}

@test "--prune-empty-dirs removes empty directories in destination" {
  run "$SCRIPT" --prune-empty-dirs "$SRC" "$DEST"
  [ "$status" -eq 0 ]

  [ ! -e "$DEST/empty-dir" ]
  [ -f "$DEST/app.sh" ]
}

@test "--dry-run previews copy and delete actions without modifying disk" {
  # Case 1: Destination does not exist yet
  run "$SCRIPT" --dry-run "$SRC" "$DEST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"app.sh"* ]]
  [ ! -e "$DEST" ]

  # Case 2: Existing destination with stale file under --sync --dry-run
  "$SCRIPT" "$SRC" "$DEST"
  printf 'stale\n' > "$DEST/stale.txt"

  run "$SCRIPT" --sync --dry-run "$SRC" "$DEST"
  [ "$status" -eq 0 ]
  [[ "$output" == *"deleting stale.txt"* ]]
  [ -f "$DEST/stale.txt" ]
}

@test "displays help and rejects missing/extra arguments or nonexistent source" {
  run "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: cp-vcs"* ]]

  run "$SCRIPT" "$SRC"
  [ "$status" -eq 1 ]

  run "$SCRIPT" "$BATS_TEST_TMPDIR/missing" "$DEST"
  [ "$status" -eq 1 ]
}
