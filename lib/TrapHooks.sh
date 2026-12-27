# @file TrapHooks.sh
# @brief LIFO trap hook registration and chaining for Bash signals.
# @description Provides `TrapHooks::add` to register multiple cleanup or error handlers on
#   `EXIT`, `ERR`, `INT`, `TERM`, and `HUP` without overwriting previously installed traps.
#   Hooks execute in Last-In, First-Out (LIFO) order while preserving the original exit status
#   and `$BASH_COMMAND`.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

[[ -n "${__TRAP_HOOKS_SOURCED:-}" ]] && return 0
readonly __TRAP_HOOKS_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_TRAP_USAGE=3       # Unknown option or missing command/signal argument
readonly E_TRAP_UNSUPPORTED=5 # Unsupported signal name

# ------------------------------------------------------------------------------
# Internal State
# ------------------------------------------------------------------------------

declare -ga _TRAP_HOOKS_EXIT=()
declare -ga _TRAP_HOOKS_ERR=()
declare -ga _TRAP_HOOKS_INT=()
declare -ga _TRAP_HOOKS_TERM=()
declare -ga _TRAP_HOOKS_HUP=()

declare -gA _TRAP_HOOKS_INSTALLED=(
  [EXIT]=0
  [ERR]=0
  [INT]=0
  [TERM]=0
  [HUP]=0
)

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Normalizes a signal name to uppercase without a leading `SIG` prefix and
#   verifies that it is supported (`EXIT`, `ERR`, `INT`, `TERM`, `HUP`).
#
# @arg $1 string Name of the destination variable (passed by reference).
# @arg $2 string Raw signal name (e.g., "EXIT", "exit", "SIGINT").
#
# @exitcode 0 Signal is supported; normalized name assigned to nameref.
# @exitcode 5 ($E_TRAP_UNSUPPORTED) Signal is not supported.
TrapHooks::private::normalize_signal() {
  local -n _trap_o_sig="$1"
  local l_trap_sig="${2^^}"
  l_trap_sig="${l_trap_sig#SIG}"

  case "$l_trap_sig" in
    EXIT | ERR | INT | TERM | HUP)
      _trap_o_sig="$l_trap_sig"
      return 0
      ;;
    *)
      _trap_o_sig="$l_trap_sig"
      return "$E_TRAP_UNSUPPORTED"
      ;;
  esac
}

# @description Internal trap dispatcher invoked when a hooked signal fires. Resets the signal
#   trap, executes all registered hooks in LIFO order while preserving the triggering `$?`
#   exit status and `$BASH_COMMAND` across every hook, and returns the original exit code.
#
# @arg $1 string Normalized signal name (`EXIT`, `ERR`, `INT`, `TERM`, or `HUP`).
# @arg $2 string Optional original `$BASH_COMMAND` captured when the trap fired.
#
# @exitcode int The original `$?` exit status prior to entering the trap handler.
TrapHooks::private::run_hooks() {
  local l_exit_code=$?
  local l_sig="$1"
  # shellcheck disable=SC2034
  local _TRAP_HOOKS_ORIG_CMD="${2:-}"

  trap - "$l_sig"

  local -n _trap_hooks="_TRAP_HOOKS_${l_sig}"
  local l_i
  for ((l_i = ${#_trap_hooks[@]} - 1; l_i >= 0; l_i--)); do
    if ((l_exit_code == 0)); then
      eval "${_trap_hooks[$l_i]}" || true
    else
      { (exit "$l_exit_code") || eval "${_trap_hooks[$l_i]}"; } || true
    fi
  done

  return "$l_exit_code"
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Registers a shell command or function call to run when the specified signal
#   is triggered. Multiple hooks on the same signal execute in LIFO (stack) order, and any
#   pre-existing `trap` handler is preserved as the earliest item in the chain.
#
# @option -q | --quiet Suppress error messages written to stderr.
# @option -- Stop option parsing; treat remaining arguments as `<command>` and `<signal>`.
#
# @arg $1 string Shell command or function name to execute when the signal fires.
# @arg $2 string Signal name: `EXIT`, `ERR`, `INT`, `TERM`, or `HUP` (case-insensitive, `SIG` prefix optional).
#
# @stderr Diagnostic error message on missing arguments or unsupported signal (unless -q/--quiet is passed).
#
# @exitcode 0 Hook registered successfully.
# @exitcode 3 ($E_TRAP_USAGE) Unknown option or missing command/signal argument.
# @exitcode 5 ($E_TRAP_UNSUPPORTED) Unsupported signal name.
#
# @example
#   TrapHooks::add "rm -rf '$tmp_dir'" EXIT
#   TrapHooks::add "cleanup_handler" INT
TrapHooks::add() {
  local l_quiet=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -q | --quiet)
        l_quiet=1
        shift
        ;;
      --)
        shift
        break
        ;;
      -*)
        ((!l_quiet)) && echo "Unknown option: $1" >&2
        return "$E_TRAP_USAGE"
        ;;
      *)
        break
        ;;
    esac
  done

  local l_cmd="${1-}"
  local l_raw_sig="${2-}"

  if [[ -z "$l_cmd" ]]; then
    ((!l_quiet)) && echo "Trap hook command is missing" >&2
    return "$E_TRAP_USAGE"
  fi

  if [[ -z "$l_raw_sig" ]]; then
    ((!l_quiet)) && echo "Trap signal is missing" >&2
    return "$E_TRAP_USAGE"
  fi

  local l_sig=""
  if ! TrapHooks::private::normalize_signal l_sig "$l_raw_sig"; then
    ((!l_quiet)) && echo "Unsupported trap signal: $l_raw_sig" >&2
    return "$E_TRAP_UNSUPPORTED"
  fi

  local -n _trap_target_hooks="_TRAP_HOOKS_${l_sig}"

  if [[ "${_TRAP_HOOKS_INSTALLED[$l_sig]}" == "0" ]]; then
    local l_existing_trap=""
    l_existing_trap=$(trap -p "$l_sig" || true)

    if [[ -n "$l_existing_trap" ]]; then
      local l_quoted_cmd="${l_existing_trap#trap -- }"
      l_quoted_cmd="${l_quoted_cmd% "$l_sig"}"
      # Rewrite references to $BASH_COMMAND / ${BASH_COMMAND} so the captured original
      # command is referenced safely without string interpolation or quoting issues.
      l_quoted_cmd="${l_quoted_cmd//\$\{BASH_COMMAND\}/\$\{_TRAP_HOOKS_ORIG_CMD\}}"
      l_quoted_cmd="${l_quoted_cmd//\$BASH_COMMAND/\$_TRAP_HOOKS_ORIG_CMD}"
      _trap_target_hooks+=("eval $l_quoted_cmd")
    fi

    case "$l_sig" in
      EXIT) trap 'TrapHooks::private::run_hooks EXIT "$BASH_COMMAND"' EXIT ;;
      ERR) trap 'TrapHooks::private::run_hooks ERR "$BASH_COMMAND"' ERR ;;
      INT) trap 'TrapHooks::private::run_hooks INT "$BASH_COMMAND"' INT ;;
      TERM) trap 'TrapHooks::private::run_hooks TERM "$BASH_COMMAND"' TERM ;;
      HUP) trap 'TrapHooks::private::run_hooks HUP "$BASH_COMMAND"' HUP ;;
    esac

    _TRAP_HOOKS_INSTALLED[$l_sig]=1
  fi

  # Also allow newly added hooks to reference $BASH_COMMAND safely
  l_cmd="${l_cmd//\$\{BASH_COMMAND\}/\$\{_TRAP_HOOKS_ORIG_CMD\}}"
  l_cmd="${l_cmd//\$BASH_COMMAND/\$_TRAP_HOOKS_ORIG_CMD}"

  _trap_target_hooks+=("$l_cmd")
  return 0
}
