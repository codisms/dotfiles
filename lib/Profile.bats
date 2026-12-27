#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/Profile.sh"
  export COLOR_MODE="off"
  export HOME="$BATS_TEST_TMPDIR/home"
  export XDG_CONFIG_HOME="$HOME/.config"
  mkdir -p "$HOME" "$XDG_CONFIG_HOME"

  SRC_DIR="$BATS_TEST_TMPDIR/dotfiles"
  mkdir -p "$SRC_DIR"
}

@test "Profile::add_env writes snippet with explicit or auto-generated filename and records uninstall step" {
  local uninstall_script="$BATS_TEST_TMPDIR/uninstall.sh"
  local out_log="$BATS_TEST_TMPDIR/add_env.out"
  UninstallGenerator::init -q --filename "$uninstall_script"

  Profile::add_env 'export FOO="--bar=baz"' "10.foo.sh" > "$out_log"
  [[ "$(< "$out_log")" == *"Creating file 10.foo.sh"* ]]
  [ -f "$XDG_CONFIG_HOME/profile/env/10.foo.sh" ]
  [ "$(< "$XDG_CONFIG_HOME/profile/env/10.foo.sh")" = 'export FOO="--bar=baz"' ]

  # Auto-generated UUID filename when $2 is omitted
  Profile::add_env -q 'export AUTO_ENV=1'
  local count
  count=$(find "$XDG_CONFIG_HOME/profile/env" -type f | wc -l | tr -d ' ')
  [ "$count" -eq 2 ]

  UninstallGenerator::close
  grep -Fq "deep_rm \"$XDG_CONFIG_HOME/profile/env/10.foo.sh\"" "$uninstall_script"
}

@test "Profile::add_rc writes snippet to profile/rc and supports -- end-of-options" {
  run Profile::add_rc -- '-n leading-dash-text' "20.rc.sh"
  [ "$status" -eq 0 ]
  [ -f "$XDG_CONFIG_HOME/profile/rc/20.rc.sh" ]
  [ "$(< "$XDG_CONFIG_HOME/profile/rc/20.rc.sh")" = '-n leading-dash-text' ]
}

@test "Profile::add_env_symlink creates symlink in profile/env using default basename or custom name" {
  local src_file="$SRC_DIR/01.homebrew.sh"
  # shellcheck disable=SC2016
  printf 'eval "$(/opt/homebrew/bin/brew shellenv)"\n' > "$src_file"

  Profile::add_env_symlink -q "$src_file"
  [ -L "$XDG_CONFIG_HOME/profile/env/01.homebrew.sh" ]
  [ "$(readlink -f "$XDG_CONFIG_HOME/profile/env/01.homebrew.sh")" = "$(readlink -f "$src_file")" ]

  Profile::add_env_symlink -q "$src_file" "02.custom.sh"
  [ -L "$XDG_CONFIG_HOME/profile/env/02.custom.sh" ]
}

@test "Profile::add_rc_symlink creates symlink in profile/rc and replaces existing target" {
  local src_file="$SRC_DIR/50.aliases.sh"
  printf 'alias gs="git status"\n' > "$src_file"

  mkdir -p "$XDG_CONFIG_HOME/profile/rc"
  printf 'stale\n' > "$XDG_CONFIG_HOME/profile/rc/50.aliases.sh"

  Profile::add_rc_symlink -q "$src_file"
  [ -L "$XDG_CONFIG_HOME/profile/rc/50.aliases.sh" ]
  [ "$(readlink -f "$XDG_CONFIG_HOME/profile/rc/50.aliases.sh")" = "$(readlink -f "$src_file")" ]
}

@test "Profile functions return E_PROFILE_USAGE and E_PROFILE_NO_SOURCE on invalid inputs" {
  run Profile::add_env
  [ "$status" -eq "$E_PROFILE_USAGE" ]

  run Profile::add_rc --unknown-flag "text"
  [ "$status" -eq "$E_PROFILE_USAGE" ]

  run Profile::add_env_symlink
  [ "$status" -eq "$E_PROFILE_USAGE" ]

  run Profile::add_rc_symlink --unknown-flag "$SRC_DIR/any.sh"
  [ "$status" -eq "$E_PROFILE_USAGE" ]

  run Profile::add_env_symlink "$SRC_DIR/missing.sh"
  [ "$status" -eq "$E_PROFILE_NO_SOURCE" ]

  run Profile::add_rc_symlink "$SRC_DIR/missing.sh"
  [ "$status" -eq "$E_PROFILE_NO_SOURCE" ]
}

@test "Profile::add_env_symlink and Profile::add_rc_symlink support directory symlinks" {
  local env_dir="$SRC_DIR/profile/env"
  local rc_dir="$SRC_DIR/profile/rc"
  mkdir -p "$env_dir" "$rc_dir"
  printf 'export DIR_ENV=1\n' > "$env_dir/01.env.sh"
  printf 'alias drc="echo ok"\n' > "$rc_dir/01.rc.sh"

  Profile::add_env_symlink -q "$env_dir" "dotfiles"
  [ -L "$XDG_CONFIG_HOME/profile/env/dotfiles" ]
  [ -d "$XDG_CONFIG_HOME/profile/env/dotfiles" ]
  [ "$(readlink -f "$XDG_CONFIG_HOME/profile/env/dotfiles")" = "$(readlink -f "$env_dir")" ]

  Profile::add_rc_symlink -q "$rc_dir" "dotfiles"
  [ -L "$XDG_CONFIG_HOME/profile/rc/dotfiles" ]
  [ -d "$XDG_CONFIG_HOME/profile/rc/dotfiles" ]
  [ "$(readlink -f "$XDG_CONFIG_HOME/profile/rc/dotfiles")" = "$(readlink -f "$rc_dir")" ]
}
