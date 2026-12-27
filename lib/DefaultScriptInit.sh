# @file DefaultScriptInit.sh
# @brief Standard initialization boilerplate for Bash 5+ scripts.
# @description Configures strict error handling (`errexit`, `errtrace`, `functrace`, `nounset`,
#   `pipefail`), parses `--debug` for `xtrace`, provides `echoc` formatting, installs a
#   stack-trace `ERR` handler via `Error::init`, and normalizes positional arguments.
# shellcheck shell=bash

[[ -n "${__DEFAULT_SCRIPT_INIT_SOURCED:-}" ]] && return 0
readonly __DEFAULT_SCRIPT_INIT_SOURCED=1

# Target: Require Bash 5.0 or newer
if ((BASH_VERSINFO[0] < 5)); then
  if [[ -x "/usr/local/bin/bash" ]]; then
    echo "Forcing a reload of bash using /usr/local/bin/bash" >&2
    exec "/usr/local/bin/bash" "$0" "$@"
  elif [[ -x "/opt/homebrew/bin/bash" ]]; then
    echo "Forcing a reload of bash using /opt/homebrew/bin/bash" >&2
    exec "/opt/homebrew/bin/bash" "$0" "$@"
  fi
fi

if ((BASH_VERSINFO[0] < 5)); then
  echo "Error: Bash 5.0+ is required (detected ${BASH_VERSION}). Please install an updated bash package." >&2
  exit 1
fi

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Shell Options
# ------------------------------------------------------------------------------

if [[ -z "${BATS_VERSION:-}" ]]; then
  set -o errexit   # -e : Exit immediately if a command exits with a non-zero status.
  set -o errtrace  # -E : Inherit ERR traps in functions, command substitutions, and subshells.
  set -o functrace # -T : Inherit DEBUG and RETURN traps in functions, command substitutions, and subshells.
  set -o nounset   # -u : Treat unset variables and parameters as an error when expanding.
  set -o pipefail  #    : Return the exit status of the last command in a pipeline to fail.
fi

# ------------------------------------------------------------------------------
# Detect --debug Flag
# ------------------------------------------------------------------------------

DEBUG=0
_init_args=()
_past_double_dash=0

for _init_arg in "$@"; do
  if [[ "$_init_arg" == "--" ]]; then
    _past_double_dash=1
    _init_args+=("$_init_arg")
  elif ((!_past_double_dash)) && [[ "$_init_arg" == "--debug" ]]; then
    DEBUG=1
  else
    _init_args+=("$_init_arg")
  fi
done

set -- ${_init_args[@]+"${_init_args[@]}"}
unset _init_args _past_double_dash _init_arg

if ((DEBUG)); then
  _xtrace_filter() {
    awk '
    match($0, /\[[0-9]{4,}ms\]/) {
      num = substr($0, RSTART + 1, RLENGTH - 4)
      formatted = ""
      while (length(num) > 3) {
        formatted = "," substr(num, length(num) - 2) formatted
        num = substr(num, 1, length(num) - 3)
      }
      formatted = "[" num formatted "ms]"
      $0 = substr($0, 1, RSTART - 1) formatted substr($0, RSTART + RLENGTH)
    }
    { print; fflush() }
  '
  }

  color_mode="${COLOR_MODE:-}"
  enable_colors=0
  case "${color_mode,,}" in
    on) enable_colors=1 ;;
    off) enable_colors=0 ;;
    *)
      if [[ -t 1 && -z "${NO_COLOR+x}" ]]; then
        enable_colors=1
      fi
      ;;
  esac

  if { true >&3; } 2> /dev/null; then
    [[ "${color_mode,,}" != "on" ]] && enable_colors=0
    exec 3> >(_xtrace_filter >&3)
  else
    exec 3> >(_xtrace_filter >&1)
  fi
  export BASH_XTRACEFD=3

  # shellcheck disable=SC2034
  SCRIPT_START_TIMESTAMP=${EPOCHREALTIME/./}

  if ((enable_colors)); then
    export PS4=$'+ \e[36m[$(( (${EPOCHREALTIME/./} - SCRIPT_START_TIMESTAMP) / 1000 ))ms] [$(basename "${BASH_SOURCE[0]:-main}"):${LINENO}]\e[0m '
  else
    export PS4='+ [$(( (${EPOCHREALTIME/./} - SCRIPT_START_TIMESTAMP) / 1000 ))ms] [$(basename "${BASH_SOURCE[0]:-main}"):${LINENO}] '
  fi

  unset color_mode enable_colors

  set -o xtrace
fi

readonly DEBUG

# ------------------------------------------------------------------------------
# Load libraries
# ------------------------------------------------------------------------------

source "$(dirname "${BASH_SOURCE[0]}")/Arguments.sh"
source "$(dirname "${BASH_SOURCE[0]}")/Echoc.sh"
source "$(dirname "${BASH_SOURCE[0]}")/Error.sh"

# ------------------------------------------------------------------------------
# Error Handling & Stack Trace (disabled under BATS)
# ------------------------------------------------------------------------------

if [[ -z "${BATS_VERSION:-}" ]]; then
  Error::init
elif ((DEBUG)); then
  # Under BATS, Error::init is skipped, so flush the FD 3 trace filter on exit
  trap 'unset BASH_XTRACEFD; exec 3>&-; wait 2>/dev/null || true' EXIT
fi

# ------------------------------------------------------------------------------
# Normalize Positional Arguments & Export Script Metadata
# ------------------------------------------------------------------------------

_init_norm_args=()
Arguments::normalize _init_norm_args "$@"
set -- ${_init_norm_args[@]+"${_init_norm_args[@]}"}
unset _init_norm_args

# shellcheck disable=SC2034
if [[ -e "$0" ]]; then
  SCRIPT_DIR="$(dirname "$(realpath "$0")")"
else
  SCRIPT_DIR="$PWD"
fi
# shellcheck disable=SC2034
SCRIPT_NAME="$(basename "$0")"

# shellcheck disable=SC2034
SUDO=$(command -v sudo || true)
