# @file Array.sh
# @brief Array inspection and membership utilities for Bash.
# @description Provides functions (Array::*) for testing element membership and inspecting
#   positional/array collections safely under `set -euo pipefail`.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

[[ -n "${__ARRAY_HELPER_SOURCED:-}" ]] && return 0
readonly __ARRAY_HELPER_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_ARRAY_NOT_FOUND=1 # Target element was not found in the provided items
readonly E_ARRAY_USAGE=3     # Missing target element argument

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Checks whether a target value exists among the remaining positional arguments.
#   Supports exact matching (default) or case-insensitive matching via `--ignore-case`.
#   Flag-like target values (e.g., `"-v"` or `"--test"`) are treated as literal search targets.
#
# @option --ignore-case Perform case-insensitive comparison.
# @option -- Stop option parsing; treat the next argument as the literal target value.
#
# @arg $1 string Target value to search for (may be empty `""`).
# @arg $@ any Zero or more elements to search through (e.g., `"${my_array[@]}"`).
#
# @stderr Diagnostic error message if no target argument is provided.
#
# @exitcode 0 Target element was found.
# @exitcode 1 ($E_ARRAY_NOT_FOUND) Target element was not found.
# @exitcode 3 ($E_ARRAY_USAGE) Missing target argument.
#
# @example
#   local items=("apple" "banana" "cherry")
#   if Array::contains "banana" "${items[@]}"; then
#     echo "Found!"
#   fi
Array::contains() {
  local l_ignore_case=0

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --ignore-case)
        l_ignore_case=1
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

  if [[ $# -eq 0 ]]; then
    echo "Target element is missing" >&2
    return "$E_ARRAY_USAGE"
  fi

  local l_target="$1"
  shift

  local l_element=""
  if ((l_ignore_case)); then
    local l_target_lower="${l_target,,}"
    for l_element in "$@"; do
      [[ "${l_element,,}" == "$l_target_lower" ]] && return 0
    done
  else
    for l_element in "$@"; do
      [[ "$l_element" == "$l_target" ]] && return 0
    done
  fi

  return "$E_ARRAY_NOT_FOUND"
}
