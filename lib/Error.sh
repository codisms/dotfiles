# @file Error.sh
# @brief Stack trace and colorized error summary handling for Bash `ERR` traps.
# @description
#   Installs an `ERR` trap handler that prints the failing command, its exit
#   status, and a full call stack trace to `stderr`, colorizing the error output
#   when `stderr` is a terminal or color output is forced.
#
#   Caller is responsible for setting shell options (`set -eEuo pipefail`).
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

# Prevent multiple sourcing
[[ -n "${_BL_ERROR_LOADED:-}" ]] && return 0
readonly _BL_ERROR_LOADED=1

# ------------------------------------------------------------------------------
# Internal State
# ------------------------------------------------------------------------------

_BL_ERR_IN_ERR=0
_BL_ERR_LIB_FILE="${BASH_SOURCE[0]}"

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Determine whether error output written to `stderr` should be colorized.
# @internal
# @noargs
# @exitcode 0 Color output is enabled.
# @exitcode 1 Color output is disabled.
Error::private::should_color() {
  [[ -n "${NO_COLOR:-}" ]] && return 1
  [[ "${FORCE_COLOR:-0}" == "1" || "${CLICOLOR_FORCE:-0}" == "1" ]] && return 0
  [[ -t 2 ]]
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Print the current call stack with function names, canonical source paths,
#   and line numbers, omitting internal frames from this library.
# @noargs
# @stdout Formatted stack trace lines.
# @exitcode 0 Always succeeds.
Error::print_stack_trace() {
  printf 'Stack trace:\n'

  local l_lib_base
  l_lib_base=$(basename "$_BL_ERR_LIB_FILE")

  local l_i
  for ((l_i = 1; l_i < ${#FUNCNAME[@]}; l_i++)); do
    local l_func="${FUNCNAME[$l_i]}"
    local l_line="${BASH_LINENO[$((l_i - 1))]}"
    local l_src="${BASH_SOURCE[$l_i]:-unknown}"

    if [[ "$l_src" != "unknown" && -e "$l_src" ]]; then
      l_src=$(realpath "$l_src" 2> /dev/null || printf '%s' "$l_src")
    fi

    if [[ ! "$l_func" =~ ^(Error::on_error|Error::print_stack_trace)$ || "$(basename "$l_src")" != "$l_lib_base" ]]; then
      printf '  at %s() in %s:%s\n' "$l_func" "$l_src" "$l_line"
    fi
  done
}

# @description Handle an `ERR` trap by printing the failing command, its exit status,
#   and a call stack trace to `stderr`, then exiting with the failing status code.
# @arg $1 string Optional failing command string (defaults to `$BASH_COMMAND`).
# @stderr Colorized or plain error summary and stack trace.
# @exitcode int Exits with the failing command's exit status.
Error::on_error() {
  local l_exit_code=$?
  local l_cmd="${1:-$BASH_COMMAND}"
  ((_BL_ERR_IN_ERR)) && return "$l_exit_code"
  _BL_ERR_IN_ERR=1

  local l_msg="Error: command \"${l_cmd}\" exited with status ${l_exit_code}"
  if declare -F echoc > /dev/null 2>&1; then
    echoc :error: "$l_msg" >&2
  elif Error::private::should_color; then
    printf '\033[31m%s\033[0m\n' "$l_msg" >&2
  else
    printf '%s\n' "$l_msg" >&2
  fi

  Error::print_stack_trace >&2
  echo "Exit code $l_exit_code"
  exit "$l_exit_code"
}

# @description Install the `ERR` trap handler for stack-trace error reporting.
#   Does not modify shell options (`set -o`); configure `errexit`, `errtrace`,
#   `nounset`, and `pipefail` in the calling script.
# @noargs
# @exitcode 0 Always succeeds.
# @example
#   set -o errexit
#   set -o errtrace
#   set -o nounset
#   set -o pipefail
#   source "/path/to/Error.sh"
#   Error::init
Error::init() {
  _BL_ERR_IN_ERR=0
  trap 'Error::on_error "$BASH_COMMAND"' ERR
}
