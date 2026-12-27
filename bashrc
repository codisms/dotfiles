# shellcheck shell=bash

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

[[ -n "${__BASHRC_SOURCED:-}" ]] && return
__BASHRC_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading .bashrc"

export INTERACTIVE_SHELL=bash

# Ensure XDG vars exist even in non-login shells where .bash_profile wasn't run
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
export XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"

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

# Fallback: Load shared environment files if .bash_profile did not run
_source_profile_dir "$XDG_CONFIG_HOME/profile/env"

# Include original .bashrc if it exists
# shellcheck source=/dev/null
[[ -f ~/.bashrc.orig ]] && source ~/.bashrc.orig

# Enable programmable completion features
# Enable programmable completion features
if ! shopt -oq posix; then
  if [[ -n "${HOMEBREW_PREFIX:-}" && -f "$HOMEBREW_PREFIX/etc/profile.d/bash_completion.sh" ]]; then
    # Homebrew bash-completion@2 (automatically loads $HOMEBREW_PREFIX/etc/bash_completion.d/*)
    # shellcheck source=/dev/null
    source "$HOMEBREW_PREFIX/etc/profile.d/bash_completion.sh"
  else
    # Fall back to system bash-completion (Ubuntu / Linux)
    if [[ -f /usr/share/bash-completion/bash_completion ]]; then
      # shellcheck source=/dev/null
      source /usr/share/bash-completion/bash_completion
    elif [[ -f /etc/bash_completion ]]; then
      # shellcheck source=/dev/null
      source /etc/bash_completion
    fi

    # Manually load Homebrew formula completions when bash-completion@2 isn't installed
    if [[ -n "${HOMEBREW_PREFIX:-}" && -d "$HOMEBREW_PREFIX/etc/bash_completion.d" ]]; then
      for _comp in "$HOMEBREW_PREFIX/etc/bash_completion.d"/*; do
        if [[ -r "$_comp" && -f "$_comp" ]]; then
          # shellcheck disable=SC1090
          source "$_comp"
        fi
      done
      unset _comp
    fi
  fi
fi

######################################################################################################################
# Vi Mode & Prompt Setup (mirrors .zshrc)

set -o vi

# Display [ VIM ] badge in command (normal) mode using Readline (Bash 4.3+)
bind 'set show-mode-in-prompt on'
bind 'set vi-ins-mode-string ""'
bind 'set vi-cmd-mode-string "\1\e[43;30m\2 [ VIM ] \1\e[0m\2 "'

# Static ANSI prompt colors & icons (computed once at startup)
_C_BLUE=$'\001\e[34m\002'
_C_GREEN=$'\001\e[32m\002'
_C_RED=$'\001\e[31m\002'
_C_YELLOW=$'\001\e[33m\002'
_C_BOLD_RED=$'\001\e[1;31m\002'
_C_BOLD_MAGENTA=$'\001\e[1;35m\002'
_C_BLINK=$'\001\e[5m\002'
_C_NO_BLINK=$'\001\e[25m\002'
_C_RESET=$'\001\e[0m\002'

_GIT_DIRTY_ICON="${_C_BOLD_RED}✱${_C_RESET}"
_GIT_AHEAD_ICON="${_C_BOLD_MAGENTA}⇡${_C_RESET}"
_GIT_BEHIND_ICON="${_C_BOLD_MAGENTA}⁞⇡✚✤${_C_RESET}"

# Static host formatting (mirrors .zshrc's _prompt_host)
_prompt_host="\h"
if [[ "${HOSTNAME:-}" == *.local ]]; then
  _prompt_host="${_C_BLINK}${_prompt_host}${_C_NO_BLINK}"
fi
if ((EUID == 0)); then
  _prompt_host="${_C_RED}${_prompt_host}${_C_RESET}"
fi

# Fast native Git status matching Zsh's porcelain=v2 parser
_git_prompt_str=""
_update_git_prompt() {
  local d="$PWD"
  while [[ -n "$d" && ! -e "$d/.git" ]]; do
    d="${d%/*}"
  done
  [[ -z "$d" && ! -e "/.git" ]] && {
    _git_prompt_str=""
    return
  }

  local line branch="" ahead=0 behind=0 dirty=0
  local git_out

  git_out=$(git status --porcelain=v2 --branch 2> /dev/null) || {
    _git_prompt_str=""
    return
  }

  while IFS= read -r line; do
    case "$line" in
      "# branch.head "*) branch="${line#\# branch.head }" ;;
      "# branch.ab "*)
        local ab="${line#\# branch.ab }"
        ahead="${ab%% *}"
        ahead="${ahead#+}"
        behind="${ab##* }"
        behind="${behind#-}"
        ;;
      [12u?]\ *) dirty=1 ;;
    esac
  done <<< "$git_out"

  [[ "$branch" == "(detached)" ]] && branch=$(git rev-parse --short HEAD 2> /dev/null)

  local status_icon=""
  ((dirty)) && status_icon="$_GIT_DIRTY_ICON"

  local remote_icon=""
  ((ahead > 0)) && remote_icon+="$_GIT_AHEAD_ICON"
  ((behind > 0)) && remote_icon+="$_GIT_BEHIND_ICON"

  _git_prompt_str="(${_C_YELLOW}${branch}${_C_RESET}${status_icon})${remote_icon}"
}

# Sub-second command timer (Bash 5.0+)
_cmd_start_time=""
_cmd_running=0

_record_cmd_start() {
  [[ "$BASH_COMMAND" == "_build_prompt"* ]] && return
  if ((!_cmd_running)); then
    _cmd_start_time=$EPOCHREALTIME
    _cmd_running=1
  fi
}
trap '_record_cmd_start' DEBUG

_build_prompt() {
  local last_exit=$?
  local end_time=$EPOCHREALTIME
  _update_git_prompt

  local duration_str=""
  if ((_cmd_running)) && [[ -n "$_cmd_start_time" ]]; then
    _cmd_running=0
    local s_sec=${_cmd_start_time%.*} s_us=${_cmd_start_time#*.}
    local e_sec=${end_time%.*} e_us=${end_time#*.}
    local start_ms=$((10#$s_sec * 1000 + 10#${s_us:0:3}))
    local end_ms=$((10#$e_sec * 1000 + 10#${e_us:0:3}))
    local elapsed_ms=$((end_ms - start_ms))

    if ((elapsed_ms >= 1500)); then
      local total_cs=$(((elapsed_ms + 5) / 10))
      local mins=$((total_cs / 6000))
      local rem_cs=$((total_cs % 6000))
      local secs=$((rem_cs / 100))
      local cs=$((rem_cs % 100))
      if ((mins > 0)); then
        printf -v duration_str "%s[%dm %d.%02ds]%s " "$_C_BLUE" "$mins" "$secs" "$cs" "$_C_RESET"
      else
        printf -v duration_str "%s[%d.%02ds]%s " "$_C_BLUE" "$secs" "$cs" "$_C_RESET"
      fi
    fi
  fi

  # Compute %2~ equivalent without spawning a subshell
  local p="${PWD/#$HOME/\~}"
  local parent="${p%/*}"
  local pwd_str
  if [[ "$parent" == "$p" || -z "$parent" ]]; then
    pwd_str="$p"
  else
    pwd_str="${parent##*/}/${p##*/}"
  fi

  local exit_status
  if ((last_exit == 0)); then
    exit_status="${_C_GREEN}✔${_C_RESET}"
  else
    exit_status="${_C_RED}✘${_C_RESET}"
  fi

  PS1="${duration_str}${exit_status} ${_prompt_host} [${_C_GREEN}${pwd_str}${_C_RESET}]${_git_prompt_str} » "
}

# Register prompt builder cleanly without clobbering existing PROMPT_COMMAND
if [[ ";${PROMPT_COMMAND:-};" != *";_build_prompt;"* ]]; then
  PROMPT_COMMAND="_build_prompt${PROMPT_COMMAND:+; $PROMPT_COMMAND}"
fi

######################################################################################################################
# Load shared RC files

_source_profile_dir "$XDG_CONFIG_HOME/profile/rc"

######################################################################################################################
# Remove duplicate entries from $PATH and $MANPATH

_dedupe_path_var() {
  local var_name="$1"
  local current="${!var_name}"
  [[ -z "$current" ]] && return

  local result=""
  local entry
  local -a entries
  IFS=':' read -ra entries <<< "$current"

  for entry in "${entries[@]}"; do
    [[ -n "$entry" && ":$result:" != *":$entry:"* ]] && result="${result:+$result:}$entry"
  done

  printf -v "$var_name" '%s' "$result"
  export "${var_name?}"
}

_dedupe_path_var PATH
_dedupe_path_var MANPATH
unset -f _dedupe_path_var

######################################################################################################################
# Final cleanup

# Remove the functions so we don't pollute the environment
unset -f _eval_cached 2> /dev/null || true
unset -f _source_profile_dir 2> /dev/null || true
