# shellcheck shell=bash

[[ -n "${__ZSHENV_SOURCED:-}" ]] && return
__ZSHENV_SOURCED=1

# VERBOSE=1
[[ -n "${VERBOSE:-}" ]] && echo "Loading .zshenv"

export ZDOTDIR="$HOME/.config/zsh"

export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"

mkdir -p "$XDG_CONFIG_HOME"
mkdir -p "$XDG_DATA_HOME"
mkdir -p "$XDG_STATE_HOME"
mkdir -p "$XDG_CACHE_HOME"
