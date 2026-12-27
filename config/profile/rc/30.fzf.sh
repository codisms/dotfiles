# shellcheck shell=bash

if _fzf_bin=$(command -v fzf 2> /dev/null); then
  _fzf_fd=""
  if command -v fd > /dev/null 2>&1; then
    _fzf_fd="fd"
  elif command -v fdfind > /dev/null 2>&1; then
    _fzf_fd="fdfind"
  fi

  if [[ -n "$_fzf_fd" ]]; then
    export FZF_DEFAULT_COMMAND="$_fzf_fd --type f --strip-cwd-prefix --hidden --follow --exclude .git"
    export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
    export FZF_ALT_C_COMMAND="$_fzf_fd --type d --strip-cwd-prefix --hidden --follow --exclude .git"
  fi
  unset _fzf_fd

  # Optional: Subtle high-contrast layout matching Tango Dark
  export FZF_DEFAULT_OPTS='--height 40% --layout=reverse --border'

  # Load native keybindings & fuzzy completion (fzf 0.48+)
  if [[ -n "${ZSH_VERSION:-}" ]]; then
    _eval_cached "fzf-init" "$_fzf_bin" "$_fzf_bin" --zsh
  elif [[ -n "${BASH_VERSION:-}" ]]; then
    _eval_cached "fzf-init" "$_fzf_bin" "$_fzf_bin" --bash
  fi
fi
unset _fzf_bin
