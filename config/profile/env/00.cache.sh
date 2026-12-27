# shellcheck shell=bash

# Usage: _eval_cached <cache_name> <dependency_file_or_bin> <command...>
# Regenerates cache if missing or older than dependency; zcompiles on Zsh.
_eval_cached() {
  local name="$1"
  local dep="$2"
  shift 2

  local ext="${ZSH_VERSION:+zsh}${BASH_VERSION:+bash}"
  local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/shell"
  local cache_file="$cache_dir/${name}.${ext}"

  if [[ ! -f "$cache_file" || (-n "$dep" && "$dep" -nt "$cache_file") ]]; then
    mkdir -p "$cache_dir"
    "$@" >| "$cache_file"
    if [[ -n "${ZSH_VERSION:-}" ]]; then
      zcompile "$cache_file"
    fi
  fi

  # shellcheck disable=SC1090
  source "$cache_file"
}
