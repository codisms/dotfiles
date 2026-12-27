# shellcheck shell=bash

[[ -n "${__BASH_PROFILE_SOURCED:-}" ]] && return
__BASH_PROFILE_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading .bash_profile"

# XDG Base Directories (mirrors .zshenv)
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"

mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_CACHE_HOME"

_source_profile_dir() {
  local base_dir="$1"
  local label="${2:-}"
  [[ -d "$base_dir" ]] || return 0

  local -a entries=()
  local f=""
  shopt -s nullglob
  for f in "$base_dir"/* "$base_dir"/*/*; do
    [[ -f "$f" ]] && entries+=("${f##*/}|$f")
  done
  shopt -u nullglob

  ((${#entries[@]} == 0)) && return 0

  local line="" file_path=""
  while IFS= read -r line; do
    file_path="${line#*|}"
    [[ -n "${VERBOSE:-}" ]] && echo "Loading $file_path${label:+ ($label)}"
    # shellcheck disable=SC1090
    source "$file_path"
  done < <(printf '%s\n' "${entries[@]}" | LC_ALL=C sort -t '|' -k1,1)
}

# Load shared environment files BEFORE .bashrc so XDG/env vars are ready
_source_profile_dir "$XDG_CONFIG_HOME/profile/env"

# Load any local profile settings from .profile
# shellcheck source=/dev/null
[[ -f ~/.profile ]] && source ~/.profile

# Include .bashrc for interactive login shells
# shellcheck source=/dev/null
[[ -f ~/.bashrc ]] && source ~/.bashrc
