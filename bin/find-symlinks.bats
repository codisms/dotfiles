#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/find-symlinks"
  export COLOR_MODE="off"
  mkdir -p "$BATS_TEST_TMPDIR/home"
  export HOME
  HOME=$(realpath "$BATS_TEST_TMPDIR/home")
  export XDG_CONFIG_HOME="$HOME/.config"
  mkdir -p "$XDG_CONFIG_HOME"

  TARGET_DIR="$HOME/dotfiles"
  OTHER_DIR="$HOME/other"
  mkdir -p "$TARGET_DIR/sub" "$OTHER_DIR"
  touch "$TARGET_DIR/vimrc" "$TARGET_DIR/sub/init.lua" "$OTHER_DIR/notes.txt"
}

@test "finds symlinks pointing directly to target directory and files inside it" {
  ln -s "$TARGET_DIR" "$HOME/dotfiles-link"
  ln -s "$TARGET_DIR/vimrc" "$HOME/.vimrc"
  ln -s "$TARGET_DIR/sub/init.lua" "$XDG_CONFIG_HOME/init.lua"
  ln -s "$OTHER_DIR/notes.txt" "$HOME/notes-link"

  run "$SCRIPT" "$TARGET_DIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$HOME/dotfiles-link -> "* ]]
  [[ "$output" == *"$HOME/.vimrc -> "* ]]
  [[ "$output" == *"$XDG_CONFIG_HOME/init.lua -> "* ]]
  [[ "$output" != *"notes-link"* ]]
}

@test "defaults to current working directory when no argument is given" {
  ln -s "$TARGET_DIR/vimrc" "$HOME/.vimrc"

  cd "$TARGET_DIR"
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"$HOME/.vimrc -> "* ]]
}

@test "handles filenames with spaces safely" {
  touch "$TARGET_DIR/my config.txt"
  ln -s "$TARGET_DIR/my config.txt" "$HOME/my link.txt"

  run "$SCRIPT" --rm --force "$TARGET_DIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Removed: $HOME/my link.txt"* ]]
  [ ! -L "$HOME/my link.txt" ]
  [ -f "$TARGET_DIR/my config.txt" ]
}

@test "--rm prompts for confirmation and aborts on negative or empty reply" {
  ln -s "$TARGET_DIR/vimrc" "$HOME/.vimrc"

  run bash -c 'printf "n\n" | "$1" --rm "$2"' _ "$SCRIPT" "$TARGET_DIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Aborted."* ]]
  [ -L "$HOME/.vimrc" ]
}

@test "--rm removes symlinks when confirmed with y" {
  ln -s "$TARGET_DIR/vimrc" "$HOME/.vimrc"

  run bash -c 'printf "y\n" | "$1" --rm "$2"' _ "$SCRIPT" "$TARGET_DIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Removed: $HOME/.vimrc"* ]]
  [ ! -L "$HOME/.vimrc" ]
  [ -f "$TARGET_DIR/vimrc" ]
}

@test "--rm --force removes symlinks without prompting and leaves target intact" {
  ln -s "$TARGET_DIR/vimrc" "$HOME/.vimrc"
  ln -s "$TARGET_DIR/sub/init.lua" "$XDG_CONFIG_HOME/init.lua"

  run "$SCRIPT" --rm --force "$TARGET_DIR"
  [ "$status" -eq 0 ]
  [ ! -L "$HOME/.vimrc" ]
  [ ! -L "$XDG_CONFIG_HOME/init.lua" ]
  [ -f "$TARGET_DIR/vimrc" ]
  [ -f "$TARGET_DIR/sub/init.lua" ]
}

@test "rejects invalid directories, extra arguments, unknown flags, and HOME itself" {
  run "$SCRIPT" "$HOME/does-not-exist"
  [ "$status" -eq 1 ]

  run "$SCRIPT" "$HOME"
  [ "$status" -eq 1 ]
  [[ "$output" == *"cannot be your home directory"* ]]

  run "$SCRIPT" "$TARGET_DIR" "$OTHER_DIR"
  [ "$status" -eq 1 ]

  run "$SCRIPT" --unknown-flag "$TARGET_DIR"
  [ "$status" -eq 1 ]
}
