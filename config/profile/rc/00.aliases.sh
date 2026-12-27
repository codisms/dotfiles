# shellcheck shell=bash

#alias :q="cowsay -d 'You'\"'\"'re not running vim!'"
# alias psql='sudo -u postgres psql'
alias tmux0='tmux new -A'

if command -v bat > /dev/null 2>&1; then
  alias cat='bat'
elif command -v batcat > /dev/null 2>&1; then
  # Ubuntu installs it as batcat
  alias cat='batcat'
fi

if ! command -v tree > /dev/null 2>&1; then
  tree() {
    find "${1:-.}" -not -path '*/.git*' -not -name '.DS_Store' -print | sort | sed -e 's;[^/]*/;│   ;g;s;│   \([^│]*\)$;└── \1;'
  }
fi

######################################################################################################################
# ls

if _dircolors_bin=$(command -v dircolors 2> /dev/null); then
  for _dc in "$XDG_CONFIG_HOME/dircolors" "$XDG_CONFIG_HOME/.dircolors" "$HOME/.dircolors"; do
    if [[ -f "$_dc" ]]; then
      _eval_cached "dircolors" "$_dc" "$_dircolors_bin" -b "$_dc"
      break
    fi
  done
  unset _dc
fi
unset _dircolors_bin

_ls_path=$(command -v ls 2> /dev/null || true)
if [[ "${OSTYPE:-}" != darwin* || "$_ls_path" == */gnubin/* || "$_ls_path" == */gnu/* ]]; then
  # GNU ls (Linux, or Homebrew coreutils on macOS)
  alias ls='ls --color=auto --classify --human-readable'
else
  # BSD ls (Stock macOS)
  alias ls='ls -GFh'
fi
unset _ls_path

######################################################################################################################
# grep

GREP_OPTS=(
  --color=auto
  --exclude-dir=.git
  --exclude-dir=__pycache__
  --exclude-dir=target
  --exclude-dir=.venv
  --exclude-dir=venv
  --exclude-dir=node_modules
  #--line-number
)

_grep_path=$(command -v grep 2> /dev/null || true)
if [[ "${OSTYPE:-}" != darwin* || "$_grep_path" == */gnubin/* || "$_grep_path" == */gnu/* ]]; then
  GREP_REGEX_FLAG=-P
else
  GREP_REGEX_FLAG=-E
fi
unset _grep_path

if alias grep > /dev/null 2>&1; then
  unalias grep
fi

grep() {
  local l_regex_flag_specified=0
  local arg

  for arg in "$@"; do
    case "$arg" in
      --)
        break
        ;;
      --extended-regexp | --perl-regexp | --basic-regexp | --fixed-strings)
        l_regex_flag_specified=1
        break
        ;;
      -[!-]*)
        if [[ "$arg" =~ ^-[^-]*[EPGF] ]]; then
          l_regex_flag_specified=1
          break
        fi
        ;;
    esac
  done

  if ((l_regex_flag_specified)); then
    command grep "${GREP_OPTS[@]}" "$@"
  else
    command grep "$GREP_REGEX_FLAG" "${GREP_OPTS[@]}" "$@"
  fi
}

######################################################################################################################
# fd and ripgrep

# Detect fd (Homebrew / standard) vs fdfind (Ubuntu apt)
_FD_BIN=""
if command -v fd > /dev/null 2>&1; then
  _FD_BIN="fd"
elif command -v fdfind > /dev/null 2>&1; then
  _FD_BIN="fdfind"
fi

IGNORE_ANCHORED_EXCLUSIONS=()

load_anchored_exclusion() {
  local ignore_file="$XDG_CONFIG_HOME/fd/ignore"
  if [[ -r "$ignore_file" ]]; then
    local line
    while IFS= read -r line || [[ -n "$line" ]]; do
      # Strip carriage returns and trailing whitespace
      line="${line%$'\r'}"
      line="${line%"${line##*[![:space:]]}"}"

      # Match active rules starting with a leading slash
      if [[ "$line" == /* ]]; then
        IGNORE_ANCHORED_EXCLUSIONS+=("-E" "$line")
      fi
    done < "$ignore_file"
  fi
}
load_anchored_exclusion
unset -f load_anchored_exclusion

if [[ -n "$_FD_BIN" ]]; then
  fd() {
    local args=()
    local arg
    local inject_root_excludes=0

    if [[ "$PWD" == "/" ]]; then
      inject_root_excludes=1
    else
      for arg in "$@"; do
        if [[ "$arg" == "/" ]]; then
          inject_root_excludes=1
          break
        fi
      done
    fi

    ((inject_root_excludes)) && args+=("${IGNORE_ANCHORED_EXCLUSIONS[@]}")
    args+=("--no-ignore-vcs")

    command "$_FD_BIN" "${args[@]}" "$@"
  }
fi

rg() {
  local args=()
  local arg
  local ignore_file="$XDG_CONFIG_HOME/fd/ignore"
  local inject_root_excludes=0

  [[ -r "$ignore_file" ]] && args+=("--ignore-file" "$ignore_file")

  if [[ "$PWD" == "/" ]]; then
    inject_root_excludes=1
  else
    for arg in "$@"; do
      if [[ "$arg" == "/" ]]; then
        inject_root_excludes=1
        break
      fi
    done
  fi

  ((inject_root_excludes)) && args+=("${IGNORE_ANCHORED_EXCLUSIONS[@]}")
  args+=("--no-ignore-vcs")

  command rg "${args[@]}" "$@"
}

######################################################################################################################
# cp while respecting .gitgnore settings

cp() {
  local has_ignore_vcs=0
  local has_recursive=0
  local filtered_args=()
  local arg=""

  for arg in "$@"; do
    case "$arg" in
      --ignore-vcs)
        has_ignore_vcs=1
        ;;
      -R | -r | --recursive)
        has_recursive=1
        ;;
      *)
        filtered_args+=("$arg")
        ;;
    esac
  done

  if ((has_ignore_vcs)); then
    if ((!has_recursive)); then
      echo "cp: --ignore-vcs requires -R / -r / --recursive" >&2
      return 1
    fi
    cp-vcs "${filtered_args[@]}"
    return $?
  fi

  command cp "$@"
}

######################################################################################################################
# Zsh-specific aliases

if [[ -n "${ZSH_VERSION:-}" ]]; then
  zsh-reset() {
    local reload=0 arg=""
    for arg in "$@"; do
      [[ "$arg" == "--reload" ]] && reload=1
    done

    command zsh-reset "$@" || return $?

    if ((reload)); then
      exec zsh -l
    fi
  }
fi
