# @file Shell.sh
# @brief Interactive parent shell detection and ancestor process tree inspection utilities.
# @description Walks the process tree upward from a target PID to inspect ancestor processes
#   (identifying interactive and login shells) or export the nearest interactive shell as
#   `INTERACTIVE_SHELL`.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

[[ -n "${__SHELL_HELPER_SOURCED:-}" ]] && return 0
readonly __SHELL_HELPER_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Checks whether a binary name is a recognized shell either via `/etc/shells`
#   or a built-in fallback list of common shells.
#
# @arg $1 string Clean shell binary name (e.g., "zsh", "bash", "nu").
#
# @exitcode 0 Binary name is a recognized shell.
# @exitcode 1 Binary name is not a recognized shell.
Shell::private::is_known_shell() {
  local l_name="$1"
  [[ -z "$l_name" ]] && return 1

  case "$l_name" in
    sh | bash | zsh | fish | nu | pwsh | elvish | xonsh | ksh | tcsh | csh | dash)
      return 0
      ;;
  esac

  if [[ -r /etc/shells ]] && grep -Fq "/${l_name}" /etc/shells 2> /dev/null; then
    local l_line=""
    while IFS= read -r l_line; do
      [[ "$l_line" == *"/${l_name}" ]] && return 0
    done < /etc/shells
  fi

  return 1
}

# @description Classifies a process as a known shell and determines its interactive and login status.
#
# @arg $1 string Controlling terminal (`tty`, e.g., `ttys001`, `pts/0`, `?`, `??`).
# @arg $2 string Executable name (`comm`, e.g., `-zsh`, `/opt/homebrew/bin/bash`).
# @arg $3 string Full command line (`args`).
#
# @stdout Tab-separated `<clean_name>\t<is_interactive>\t<is_login>` when process is a known shell.
# @exitcode 0 Process is a recognized shell.
# @exitcode 1 Process is not a recognized shell.
Shell::private::classify_shell() {
  local l_tty="$1"
  local l_comm="$2"
  local l_args="$3"

  local l_clean_name="${l_comm##*/}"
  l_clean_name="${l_clean_name#-}"

  Shell::private::is_known_shell "$l_clean_name" || return 1

  local l_is_login=0
  local l_argv0="${l_args%%[[:space:]]*}"
  if [[ "$l_comm" == -* || "$l_argv0" == -* ]]; then
    l_is_login=1
  fi

  # Strip argv[0] (the first whitespace-delimited token in args)
  local l_arg_str="${l_args#*[[:space:]]}"
  [[ "$l_arg_str" == "$l_args" ]] && l_arg_str=""

  local l_is_interactive=1
  if [[ -z "$l_tty" || "$l_tty" == "?" || "$l_tty" == "??" ]]; then
    l_is_interactive=0
  fi

  local l_skip_next=0
  local l_tokens=()
  local l_token=""

  if [[ -n "$l_arg_str" ]]; then
    IFS=' ' read -ra l_tokens <<< "$l_arg_str"
  fi

  for l_token in ${l_tokens[@]+"${l_tokens[@]}"}; do
    if ((l_skip_next)); then
      l_skip_next=0
      continue
    fi

    case "$l_token" in
      -l | --login)
        l_is_login=1
        ;;
      -c | --command | -Command | -s | --stdin)
        l_is_interactive=0
        break
        ;;
      -[a-zA-Z]*)
        [[ "$l_token" == *l* ]] && l_is_login=1
        if [[ "$l_token" == *c* || "$l_token" == *s* ]]; then
          l_is_interactive=0
          break
        fi
        ;;
      -o | +o | --config | --env-config | --log-level | --plugin-config | --rcfile | --init-file)
        l_skip_next=1
        ;;
      +*) ;;
      *)
        l_is_interactive=0
        break
        ;;
    esac
  done

  printf '%s\t%d\t%d\n' "$l_clean_name" "$l_is_interactive" "$l_is_login"
  return 0
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Walks the ancestor process tree from `$$` to find the nearest interactive shell
#   attached to a controlling terminal and prints its clean binary name to stdout.
#
# @stdout Clean shell binary name (e.g., "zsh", "bash", "nu") if found.
#
# @exitcode 0 Interactive ancestor shell found and printed.
# @exitcode 1 No interactive ancestor shell found (e.g., detached/cron/non-TTY process).
#
# @example
#   interactive_shell=$(Shell::get_interactive || true)
Shell::get_interactive() {
  local l_pid=$$

  while ((l_pid > 1)); do
    local l_ppid="" l_tty="" l_comm="" l_args=""
    if ! read -r l_ppid l_tty l_comm l_args < <(ps -o ppid=,tty=,comm=,args= -p "$l_pid" 2> /dev/null); then
      return 1
    fi

    # Stop if process is gone or detached from a terminal (Linux: '?', macOS: '??')
    if [[ -z "$l_ppid" || ! "$l_ppid" =~ ^[0-9]+$ || "$l_tty" == "?" || "$l_tty" == "??" ]]; then
      return 1
    fi

    local l_classification=""
    if l_classification=$(Shell::private::classify_shell "$l_tty" "$l_comm" "$l_args"); then
      local l_name="" l_is_interactive=0 l_is_login=0
      IFS=$'\t' read -r l_name l_is_interactive l_is_login <<< "$l_classification"
      if ((l_is_interactive)); then
        printf '%s\n' "$l_name"
        return 0
      fi
    fi

    l_pid="$l_ppid"
  done

  return 1
}

# @description Walks the ancestor process tree starting from a target PID (default: `$$`)
#   and prints tab-separated rows with shell mode annotations (`interactive`, `login`,
#   `interactive,login`, `non-interactive`, or `-` for non-shell processes).
#
# @arg $1 int Optional starting PID (defaults to `$$`).
#
# @stdout Tab-separated table (`PID\tPPID\tUSER\tMODE\tARGS`).
# @exitcode 0 Ancestor chain printed successfully.
# @exitcode 1 Starting PID not found in process table.
#
# @example
#   Shell::get_parents | column -t -s $'\t'
Shell::get_parents() {
  local l_target="${1:-$$}"
  local -A l_ppid=() l_user=() l_tty=() l_comm=() l_args=()

  local l_pid="" l_p="" l_u="" l_t="" l_c="" l_a=""
  while read -r l_pid l_p l_u l_t l_c l_a; do
    [[ -z "$l_pid" ]] && continue
    l_ppid["$l_pid"]="$l_p"
    l_user["$l_pid"]="$l_u"
    l_tty["$l_pid"]="$l_t"
    l_comm["$l_pid"]="$l_c"
    l_args["$l_pid"]="$l_a"
  done < <(ps -axo pid=,ppid=,user=,tty=,comm=,args=)

  [[ -z "${l_ppid[$l_target]:-}" ]] && return 1

  printf 'PID\tPPID\tUSER\tMODE\tARGS\n'

  local l_curr="$l_target"
  while [[ -n "$l_curr" && "$l_curr" =~ ^[0-9]+$ && "$l_curr" -gt 0 && -n "${l_ppid[$l_curr]:-}" ]]; do
    local l_mode="-"
    local l_classification=""
    if l_classification=$(Shell::private::classify_shell "${l_tty[$l_curr]}" "${l_comm[$l_curr]}" "${l_args[$l_curr]}"); then
      local l_name="" l_is_interactive=0 l_is_login=0
      IFS=$'\t' read -r l_name l_is_interactive l_is_login <<< "$l_classification"

      local -a l_flags=()
      ((l_is_interactive)) && l_flags+=("interactive")
      ((l_is_login)) && l_flags+=("login")
      if ((${#l_flags[@]} > 0)); then
        local IFS=','
        l_mode="${l_flags[*]}"
      else
        l_mode="non-interactive"
      fi
    fi

    printf '%s\t%s\t%s\t%s\t%s\n' \
      "$l_curr" \
      "${l_ppid[$l_curr]}" \
      "${l_user[$l_curr]}" \
      "$l_mode" \
      "${l_args[$l_curr]}"

    local l_next="${l_ppid[$l_curr]}"
    [[ "$l_next" == "$l_curr" ]] && break
    l_curr="$l_next"
  done

  return 0
}

# ------------------------------------------------------------------------------
# Environment Exports
# ------------------------------------------------------------------------------

INTERACTIVE_SHELL=$(Shell::get_interactive || true)
export INTERACTIVE_SHELL
