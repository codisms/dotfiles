# shellcheck shell=bash

if _mise_bin=$(command -v mise 2> /dev/null); then
  if [[ -n "${ZSH_VERSION:-}" ]]; then
    eval "$("$_mise_bin" activate zsh)"
  elif [[ -n "${BASH_VERSION:-}" ]]; then
    eval "$("$_mise_bin" activate bash)"
  fi
fi
unset _mise_bin
