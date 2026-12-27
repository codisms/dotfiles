# @file Arguments.sh
# @brief Command-line argument normalization and option-value parsing helpers.
# @description Provides functions (Arguments::*) to expand combined short flags, split
#   `--key=value` long options, and validate/extract option arguments via stdout or namerefs.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

[[ -n "${__ARGUMENTS_SOURCED:-}" ]] && return 0
readonly __ARGUMENTS_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_ARGS_USAGE=3         # Unknown option or missing required parameter
readonly E_ARGS_MISSING_VALUE=6 # Flag argument is missing or looks like another option

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Explodes combined short flags (e.g., `-asi` -> `-a -s -i`) and splits
#   `--key=value` long options into separate arguments (`--key` `value`).
#   Stops processing flags after `--`.
#
# @arg $1 string Name of the destination array variable (passed by reference).
# @arg $@ any Positional arguments to normalize.
#
# @stderr Diagnostic error message if the destination variable name is missing.
#
# @exitcode 0 Arguments normalized successfully.
# @exitcode 3 ($E_ARGS_USAGE) Destination variable name is missing.
#
# @example
#   local args
#   Arguments::normalize args "$@"
#   set -- "${args[@]}"
Arguments::normalize() {
  local l_args_var="${1-}"
  if [[ -z "$l_args_var" ]]; then
    echo "Destination array variable name is missing" >&2
    return "$E_ARGS_USAGE"
  fi

  local -n _o_args="$l_args_var"
  shift

  _o_args=()
  local l_args_idx

  while [[ $# -gt 0 ]]; do
    if [[ "$1" == --?*=* ]]; then
      set -- "${1%%=*}" "${1#*=}" "${@:2}"
    fi

    case "$1" in
      --)
        _o_args+=("$@")
        break
        ;;
      -[!-]?*)
        for ((l_args_idx = 1; l_args_idx < ${#1}; l_args_idx++)); do
          _o_args+=("-${1:l_args_idx:1}")
        done
        ;;
      *)
        _o_args+=("$1")
        ;;
    esac
    shift
  done

  return 0
}

# @description Validates that an option flag was supplied with a non-empty value.
#   Prints the value to stdout unless a nameref variable is passed via -v / --value.
#   By default, rejects values starting with `-` so omitted arguments do not silently
#   consume the next flag. Options must precede positional arguments.
#
# @option -q | --quiet Suppress error messages written to stderr.
# @option -v | --value <var> Store the validated value in <var> instead of printing to stdout.
# @option --allow-dash Allow values beginning with `-` (e.g., negative numbers like `-42`).
#
# @arg $1 string Option flag name being parsed (used in error diagnostics, e.g., `--timeout`).
# @arg $2 string Candidate value passed for the option flag.
#
# @stdout The validated flag value if -v / --value is not specified.
# @stderr Diagnostic error message on invalid usage or missing flag value (unless -q/--quiet is passed).
#
# @exitcode 0 Value validated and retrieved/assigned.
# @exitcode 3 ($E_ARGS_USAGE) Unknown option or missing option flag name.
# @exitcode 6 ($E_ARGS_MISSING_VALUE) Option value is empty or starts with `-` (without --allow-dash).
#
# @example
#   Arguments::get_value -v quit_timeout "--quit-timeout" "${2-}" || return $?
#   offset=$(Arguments::get_value --allow-dash "--offset" "${2-}") || return $?
Arguments::get_value() {
  local l_quiet=0
  local l_allow_dash=0
  local l_value_var=""

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -q | --quiet)
        l_quiet=1
        shift
        ;;
      --allow-dash)
        l_allow_dash=1
        shift
        ;;
      -v | --value)
        if [[ $# -lt 2 || -z "$2" ]]; then
          ((!l_quiet)) && echo "Option $1 requires a variable name" >&2
          return "$E_ARGS_USAGE"
        fi
        if [[ $# -lt 3 ]]; then
          break
        fi
        l_value_var="$2"
        shift 2
        ;;
      --value=*)
        l_value_var="${1#*=}"
        if [[ -z "$l_value_var" ]]; then
          ((!l_quiet)) && echo "Option --value requires a variable name" >&2
          return "$E_ARGS_USAGE"
        fi
        shift
        ;;
      --)
        shift
        break
        ;;
      *)
        break
        ;;
    esac
  done

  if [[ $# -gt 2 ]]; then
    ((!l_quiet)) && echo "Unexpected extra argument: $3" >&2
    return "$E_ARGS_USAGE"
  fi

  local l_flag="${1-}"
  local l_val="${2-}"

  if [[ -z "$l_flag" ]]; then
    ((!l_quiet)) && echo "Option flag name is missing" >&2
    return "$E_ARGS_USAGE"
  fi

  if [[ -z "$l_val" ]] || { ((!l_allow_dash)) && [[ "$l_val" == -* ]]; }; then
    ((!l_quiet)) && echo "Error: Argument for $l_flag is missing" >&2
    return "$E_ARGS_MISSING_VALUE"
  fi

  if [[ -n "$l_value_var" ]]; then
    local -n _o_value="$l_value_var"
    _o_value="$l_val"
  else
    printf '%s\n' "$l_val"
  fi

  return 0
}
