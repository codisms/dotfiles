# shellcheck shell=bash

[[ -n "${__ZPROFILE_SOURCED:-}" ]] && return
__ZPROFILE_SOURCED=1

# VERBOSE=1
[[ -n "${VERBOSE:-}" ]] && echo "Loading .zprofile"

# PROFILE=1
[[ -n "${PROFILE:-}" ]] && zmodload zsh/zprof

# Include original .zprofile if it exists
# shellcheck source=/dev/null
[[ -f ~/.zprofile.orig ]] && source ~/.zprofile.orig

_source_profile_dir() {
  local base_dir="$1"
  local label="${2:-}"
  [[ -d "$base_dir" ]] || return 0

  local -a pairs=()
  local f=""
  for f in "$base_dir"/*.sh(N) "$base_dir"/*/*.sh(N); do
    [[ -f "$f" ]] && pairs+=("${f:t}"$'\t'"$f")
  done

  local entry="" file_path=""
  for entry in "${(@o)pairs}"; do
    file_path="${entry#*$'\t'}"
    [[ -n "${VERBOSE:-}" ]] && echo "Loading $file_path${label:+ ($label)}"
    if [[ ! -f "${file_path}.zwc" || "$file_path" -nt "${file_path}.zwc" ]]; then
      zcompile "$file_path" 2>/dev/null
    fi
    source "$file_path"
  done
}

# Load environment files
_source_profile_dir "${XDG_CONFIG_HOME:-$HOME/.config}/profile/env"

# Load any local profile settings from .profile
# shellcheck source=/dev/null
[[ -f ~/.profile ]] && source ~/.profile

# Print loading stats if enabled
if [[ -n "${PROFILE:-}" ]]; then
  zprof
fi
