# shellcheck shell=bash

[[ -n "${__ZSHRC_SOURCED:-}" ]] && return
__ZSHRC_SOURCED=1

# PROFILE=1
[[ -n "${PROFILE:-}" ]] && zmodload zsh/zprof

# VERBOSE=1
[[ -n "${VERBOSE:-}" ]] && echo "Loading .zshrc"

# Include original .zshrc if it exists
# shellcheck source=/dev/null
[[ -f ~/.zshrc.orig ]] && source ~/.zshrc.orig

export TIMEFMT=$'\nreal\t%E\nuser\t%U\nsys\t%S'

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

# Fallback: Load shared environment files if .zprofile did not run (e.g. non-login shells / tmux)
if [[ -z "${__ZPROFILE_SOURCED:-}" ]]; then
  _source_profile_dir "${XDG_CONFIG_HOME:-$HOME/.config}/profile/env" "fallback"
fi

######################################################################################################################
# Set zsh state files to be in ~/.local/state/zsh

export ZSH_STATE_DIR="$XDG_STATE_HOME/zsh"
mkdir -p "$ZSH_STATE_DIR"

# Move .zsh_sessions (macOS Terminal session restoration)
if [[ "$(uname -s)" == "Darwin" ]]; then
  [[ -d "$HOME/.zsh_sessions" ]] && mv "$HOME/.zsh_sessions" "$ZSH_STATE_DIR/sessions"
  export SHELL_SESSION_DIR="$ZSH_STATE_DIR/sessions"
  export SHELL_SESSION_FILE="$SHELL_SESSION_DIR/$TERM_SESSION_ID"
fi

# Move and cache .zcompdump (Zsh completion cache)
if ((EUID == 0)) && [[ "$HOME" != "/var/root" && "$HOME" != "/root" ]]; then
  ZSH_COMPDUMP="/tmp/zcompdump-root-${UID}"
  autoload -Uz compinit
  compinit -u -d "$ZSH_COMPDUMP"
else
  ZSH_COMPDUMP="$ZSH_STATE_DIR/zcompdump"
  if [[ -f "$HOME/.zcompdump" ]]; then
    [[ -f "$ZSH_COMPDUMP" ]] && cp -p "$ZSH_COMPDUMP" "${ZSH_COMPDUMP}.bak"
    mv "$HOME/.zcompdump" "$ZSH_COMPDUMP"
  fi

  autoload -Uz compinit
  if () { setopt localoptions extendedglob; [[ -n ${ZSH_COMPDUMP}(#qN.mh+24) || ! -f "$ZSH_COMPDUMP" ]] }; then
    compinit -u -d "$ZSH_COMPDUMP"
    [[ -f "$ZSH_COMPDUMP" ]] && zcompile "$ZSH_COMPDUMP"
  else
    compinit -u -C -d "$ZSH_COMPDUMP"
  fi
fi

autoload -U +X bashcompinit && bashcompinit

######################################################################################################################
# Plugins & Tool Integrations (Native Zsh, no Antigen/OMZ)

ZSH_PLUGIN_DIR="$XDG_DATA_HOME/zsh/plugins"
mkdir -p "$ZSH_PLUGIN_DIR"

ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=50
ZSH_HIGHLIGHT_MAXLENGTH=300

_load_plugin() {
  local repo="$1"
  local init_file="$2"
  local dir="$ZSH_PLUGIN_DIR/${repo:t}"

  if [[ ! -d "$dir" ]]; then
    git clone --depth 1 "https://github.com/${repo}.git" "$dir"
  fi

  local script="$dir/$init_file"
  if [[ -f "$script" ]]; then
    if [[ ! -f "${script}.zwc" || "$script" -nt "${script}.zwc" ]]; then
      zcompile "$script"
    fi
    # shellcheck disable=SC1090
    source "$script"
  fi
}

# Load zsh-vi-mode and zsh-autosuggestions standalone plugins
_load_plugin "jeffreytse/zsh-vi-mode" "zsh-vi-mode.plugin.zsh"
_load_plugin "zsh-users/zsh-autosuggestions" "zsh-autosuggestions.zsh"

# Load shared RC files (gcloud completions, fzf keybindings, aliases, mise)
_source_profile_dir "${XDG_CONFIG_HOME:-$HOME/.config}/profile/rc"

# Must be loaded last so it wraps fzf widgets and custom aliases
_load_plugin "zsh-users/zsh-syntax-highlighting" "zsh-syntax-highlighting.zsh"

unset -f _load_plugin

######################################################################################################################
# Custom prompt/theme (with sub-second duration timer, fast native Git status & Vi-mode badge)

zmodload zsh/datetime
setopt PROMPT_SUBST

ZSH_THEME_GIT_PROMPT_PREFIX="(%F{yellow}"
ZSH_THEME_GIT_PROMPT_SUFFIX="%f)"
ZSH_THEME_GIT_PROMPT_DIRTY="%B%F{red}✱%f%b"
ZSH_THEME_GIT_PROMPT_CLEAN=""
ZSH_THEME_GIT_PROMPT_AHEAD_REMOTE="%B%F{magenta}⇡%f%b"
ZSH_THEME_GIT_PROMPT_BEHIND_REMOTE="%B%F{magenta}⁞⇡✚✤%f%b"

_cmd_start_time=0
_cmd_duration_str=""

_record_cmd_start() {
  _cmd_start_time=$EPOCHREALTIME
}

_calc_cmd_duration() {
  if (( _cmd_start_time > 0 )); then
    local elapsed=$(( EPOCHREALTIME - _cmd_start_time ))
    _cmd_start_time=0
    if (( elapsed >= 1.5 )); then
      local -i mins=$(( elapsed / 60 ))
      local secs=$(( elapsed - (mins * 60) ))
      if (( mins > 0 )); then
        printf -v _cmd_duration_str "%%F{blue}[%dm %.2fs]%%f " "$mins" "$secs"
      else
        printf -v _cmd_duration_str "%%F{blue}[%.2fs]%%f " "$secs"
      fi
      return
    fi
  fi
  _cmd_duration_str=""
}

_git_prompt_str=""
_update_git_prompt() {
  local d="$PWD"
  while [[ -n "$d" && ! -e "$d/.git" ]]; do
    d="${d%/*}"
  done
  [[ -z "$d" && ! -e "/.git" ]] && { _git_prompt_str=""; return; }

  local line branch="" ahead=0 behind=0 dirty=0
  local git_out
  git_out=$(git status --porcelain=v2 --branch 2> /dev/null) || {
    _git_prompt_str=""
    return
  }

  for line in "${(@f)git_out}"; do
    case "$line" in
      "# branch.head "*) branch="${line#\# branch.head }" ;;
      "# branch.ab "*)
        local ab="${line#\# branch.ab }"
        ahead="${${ab%% *}/+/}"
        behind="${${ab##* }/-/}"
        ;;
      [12u?]\ *) dirty=1 ;;
    esac
  done

  [[ "$branch" == "(detached)" ]] && branch=$(git rev-parse --short HEAD 2> /dev/null)

  local status_icon="$ZSH_THEME_GIT_PROMPT_CLEAN"
  ((dirty)) && status_icon="$ZSH_THEME_GIT_PROMPT_DIRTY"

  local remote_icon=""
  ((ahead > 0)) && remote_icon+="$ZSH_THEME_GIT_PROMPT_AHEAD_REMOTE"
  ((behind > 0)) && remote_icon+="$ZSH_THEME_GIT_PROMPT_BEHIND_REMOTE"

  _git_prompt_str="${ZSH_THEME_GIT_PROMPT_PREFIX}${branch}${status_icon}${ZSH_THEME_GIT_PROMPT_SUFFIX}${remote_icon}"
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec _record_cmd_start
add-zsh-hook precmd _calc_cmd_duration
add-zsh-hook precmd _update_git_prompt

# Configure zsh-vi-mode to display your [ VIM ] badge on the right prompt (RPS1)
zvm_after_select_vi_mode() {
  case $ZVM_MODE in
    "$ZVM_MODE_NORMAL")
      RPS1="%K{yellow}%F{black} [ VIM ] %f%k"
      ;;
    *)
      RPS1=""
      ;;
  esac
}
ZVM_INIT_MODE=sourcing

_prompt_host="%m"
if [[ $EUID -eq 0 ]]; then
  _prompt_host="%F{red}${_prompt_host}%f"
fi

_exit_status="%(?.%F{green}✔%f.%F{red}✘%f)"

PROMPT="\${_cmd_duration_str}${_exit_status} ${_prompt_host} [%F{green}%2~%f]\${_git_prompt_str} » "
RPS1=""

######################################################################################################################
# Zcompile .zshenv, .zprofile and .zshrc

for _zfile in "$ZDOTDIR/.zshrc" "$ZDOTDIR/.zprofile" "$HOME/.zshenv"; do
  if [[ -f "$_zfile" && ( ! -f "${_zfile}.zwc" || "$_zfile" -nt "${_zfile}.zwc" ) ]]; then
    zcompile "$_zfile"
  fi
done
unset _zfile

######################################################################################################################
# Final cleanup

# Remove duplicate entries from $PATH, $MANPATH, and $fpath
typeset -U path manpath fpath

# Remove the functions so we don't pollute the environment
unset -f _eval_cached 2>/dev/null || true
unset -f _source_profile_dir 2> /dev/null || true

# Print loading stats if enabled
if [[ -n "${PROFILE:-}" ]]; then
  zprof
fi
