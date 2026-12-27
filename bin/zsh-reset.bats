#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/zsh-reset"
  export COLOR_MODE="off"

  export HOME="$BATS_TEST_TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  export XDG_STATE_HOME="$HOME/.local/state"
  export XDG_CACHE_HOME="$HOME/.cache"
  export XDG_DATA_HOME="$HOME/.local/share"

  mkdir -p \
    "$XDG_CONFIG_HOME/zsh" \
    "$XDG_CONFIG_HOME/profile/rc/dotfiles" \
    "$XDG_STATE_HOME/zsh" \
    "$XDG_CACHE_HOME/shell" \
    "$XDG_DATA_HOME/zsh/plugins/zsh-autosuggestions"

  # Populate mock .zwc files, zcompdump, eval cache, plugins, and history
  touch \
    "$HOME/.zshenv" \
    "$HOME/.zshenv.zwc" \
    "$XDG_CONFIG_HOME/zsh/.zshrc" \
    "$XDG_CONFIG_HOME/zsh/.zshrc.zwc" \
    "$XDG_CONFIG_HOME/profile/rc/dotfiles/00.aliases.sh" \
    "$XDG_CONFIG_HOME/profile/rc/dotfiles/00.aliases.sh.zwc" \
    "$XDG_STATE_HOME/zsh/zcompdump" \
    "$XDG_STATE_HOME/zsh/zcompdump.zwc" \
    "$XDG_CACHE_HOME/shell/fzf-init.zsh" \
    "$XDG_DATA_HOME/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"

  printf ': 1700000000:0;echo preserved\n' > "$XDG_STATE_HOME/zsh/history"
}

@test "zsh-reset removes .zwc files, zcompdump, shell cache, and plugins while preserving history" {
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Zsh environment reset complete."* ]]

  [ ! -e "$HOME/.zshenv.zwc" ]
  [ ! -e "$XDG_CONFIG_HOME/zsh/.zshrc.zwc" ]
  [ ! -e "$XDG_CONFIG_HOME/profile/rc/dotfiles/00.aliases.sh.zwc" ]
  [ ! -e "$XDG_STATE_HOME/zsh/zcompdump" ]
  [ ! -e "$XDG_STATE_HOME/zsh/zcompdump.zwc" ]
  [ ! -d "$XDG_CACHE_HOME/shell" ]
  [ ! -d "$XDG_DATA_HOME/zsh/plugins" ]

  # Source files and Zsh history remain intact
  [ -f "$HOME/.zshenv" ]
  [ -f "$XDG_CONFIG_HOME/zsh/.zshrc" ]
  [ -f "$XDG_CONFIG_HOME/profile/rc/dotfiles/00.aliases.sh" ]
  [ -f "$XDG_STATE_HOME/zsh/history" ]
}

@test "zsh-reset --keep-plugins clears caches and bytecode without deleting plugins" {
  run "$SCRIPT" --keep-plugins
  [ "$status" -eq 0 ]

  [ ! -e "$XDG_CONFIG_HOME/zsh/.zshrc.zwc" ]
  [ ! -d "$XDG_CACHE_HOME/shell" ]
  [ -f "$XDG_DATA_HOME/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh" ]
  [ -f "$XDG_STATE_HOME/zsh/history" ]
}

@test "zsh-reset displays help and rejects unknown options" {
  run "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: zsh-reset"* ]]

  run "$SCRIPT" --invalid-option
  [ "$status" -eq 1 ]
}
