# @file UninstallGenerator.sh
# @brief Generates a self-cleaning uninstall shell script as installation steps are executed.
# @description Provides functions (UninstallGenerator::*) to initialize an uninstall script,
#   record rollback/removal steps in reverse (LIFO) order, group steps under section headers,
#   and finalize or remove the generated script on exit via `TrapHooks`.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

[[ -n "${__UNINSTALL_GENERATOR_SOURCED:-}" ]] && return 0
readonly __UNINSTALL_GENERATOR_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Dependencies
# ------------------------------------------------------------------------------

source "$(dirname "${BASH_SOURCE[0]}")/Arguments.sh"
source "$(dirname "${BASH_SOURCE[0]}")/TrapHooks.sh"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_UNINSTALL_USAGE=3  # Unknown option or missing option argument
readonly E_UNINSTALL_IO_ERR=8 # Failed to create, write, or chmod the uninstall script

# ------------------------------------------------------------------------------
# Internal State
# ------------------------------------------------------------------------------

_UNINSTALL_GEN_HAS_STEPS=0
_UNINSTALL_GEN_FILENAME=""
declare -ga _UNINSTALL_GEN_STEPS=()

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Writes the boilerplate header, CLI argument parser, and helper functions
#   (`deep_rm` and `delete_and_restore_orig`) to the target uninstall script.
#
# @arg $1 string Destination file path for the uninstall script.
#
# @exitcode 0 Header written successfully.
# @exitcode >0 Failed to write to the destination file (`cat` redirection error).
#
# @internal
UninstallGenerator::private::write_header() {
  cat << 'EOF' > "$1"
#!/usr/bin/env bash

set -e
source "$(dirname "${BASH_SOURCE[0]}")/lib/DefaultScriptInit.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/Echoc.sh"

POSITIONAL_ARGS=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --debug) shift ;;
    --)
      shift
      POSITIONAL_ARGS+=("$@")
      break
      ;;
    -*)
      echoc :error: "Unknown option: $1"
      exit 1
      ;;
    *)
      POSITIONAL_ARGS+=("$1")
      shift
      ;;
  esac
done

set -- ${POSITIONAL_ARGS[@]+"${POSITIONAL_ARGS[@]}"}

deep_rm() {
  local l_target="${1-}"
  if [[ -z "$l_target" ]]; then
    echoc :error: "No target specified"
    return 1
  fi

  if [[ ! -L "$l_target" && ! -e "$l_target" ]]; then
    return 0
  fi

  local target_dir=""
  if [[ -L "$l_target" || -f "$l_target" ]]; then
    target_dir="$(dirname "$l_target")"
    echo "Removing file $l_target"
    rm "$l_target"
  elif [[ -d "$l_target" ]]; then
    # Prevent accidental deletion of root, home, or current directory
    if [[ "$l_target" == "/" || "$l_target" == "$HOME" || "$l_target" == "." || "$l_target" == ".." ]]; then
      echoc :error: "Refusing to recursively remove critical directory: $l_target"
      return 1
    fi

    target_dir="$(dirname "$l_target")"
    echo "Recursively removing directory $l_target"
    rm -rf "$l_target"
  fi

  while [[ -n "$target_dir" && "$target_dir" != "$HOME" && "$target_dir" != "/" && "$target_dir" != "." ]]; do
    # Check if anything other than .DS_Store exists in the directory
    if [[ -z "$(find "$target_dir" -mindepth 1 -maxdepth 1 ! -name '.DS_Store' 2> /dev/null)" ]]; then
      if [[ -f "$target_dir/.DS_Store" ]]; then
        rm -f "$target_dir/.DS_Store" && echo "Deleted file $target_dir/.DS_Store"
      fi

      if rmdir "$target_dir" 2> /dev/null; then
        echo "Deleted empty directory: $target_dir"
      else
        break
      fi
    else
      break
    fi

    target_dir=$(dirname "$target_dir")
  done

  return 0
}

delete_and_restore_orig() {
  local l_target="${1-}"

  if [[ -L "$l_target" || -e "$l_target" ]]; then
    deep_rm "$l_target" || return 1
  fi
  if [[ -L "${l_target}.orig" || -e "${l_target}.orig" ]]; then
    echo "Restoring ${l_target}.orig to ${l_target}"
    mv "${l_target}.orig" "${l_target}"
  fi
}

restore_renamed() {
  local l_backup="${1-}"
  local l_orig="${2-}"

  if [[ -L "$l_orig" || -e "$l_orig" ]]; then
    deep_rm "$l_orig" || return 1
  fi

  if [[ -L "$l_backup" || -e "$l_backup" ]]; then
    mkdir -p "$(dirname "$l_orig")"
    echo "Restoring ${l_backup} to ${l_orig}"
    mv "$l_backup" "$l_orig"
  fi
}

EOF
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Initializes a new uninstall script with helper functions (`deep_rm` and
#   `delete_and_restore_orig`) and registers `UninstallGenerator::close` on `EXIT`.
#   No-ops if an uninstall session is already active.
#
# @option -f | --filename <path> Output path for the generated uninstall script (default: `uninstall.sh`).
# @option -q | --quiet Suppress informational and error messages.
# @option -- Stop option parsing; treat next argument as optional initial script preamble.
#
# @arg $1 string Optional shell snippet to append immediately after the helper definitions.
#
# @stdout Status message indicating where the uninstall file is being written (unless -q/--quiet).
# @stderr Diagnostic error message on invalid options or file creation failure (unless -q/--quiet).
#
# @exitcode 0 Uninstall script initialized (or already initialized).
# @exitcode 3 ($E_UNINSTALL_USAGE) Unknown option or missing `--filename` argument.
# @exitcode 8 ($E_UNINSTALL_IO_ERR) Failed to create or write the target uninstall file.
#
# @example
#   UninstallGenerator::init --filename "/tmp/my_app_uninstall.sh"
UninstallGenerator::init() {
  if [[ -n "$_UNINSTALL_GEN_FILENAME" ]]; then
    return 0
  fi

  local l_quiet=0
  local l_filename="uninstall.sh"
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- ${l_norm_args[@]+"${l_norm_args[@]}"}

  local l_arg
  for l_arg in "$@"; do
    [[ "$l_arg" == "--" ]] && break
    [[ "$l_arg" == "-q" || "$l_arg" == "--quiet" ]] && l_quiet=1
  done

  local l_quiet_opt=()
  ((l_quiet)) && l_quiet_opt=(-q)

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -q | --quiet)
        l_quiet=1
        shift
        ;;
      -f | --filename)
        Arguments::get_value "${l_quiet_opt[@]}" -v l_filename -- "$1" "${2-}" || return "$E_UNINSTALL_USAGE"
        shift 2
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        ((!l_quiet)) && echoc :error: "Unknown option: $1"
        return "$E_UNINSTALL_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- ${l_positional_args[@]+"${l_positional_args[@]}"}

  _UNINSTALL_GEN_FILENAME="$l_filename"
  _UNINSTALL_GEN_STEPS=()
  _UNINSTALL_GEN_HAS_STEPS=0

  ((!l_quiet)) && echo "Writing uninstall file to $_UNINSTALL_GEN_FILENAME"

  if ! mkdir -p "$(dirname "$_UNINSTALL_GEN_FILENAME")"; then
    _UNINSTALL_GEN_FILENAME=""
    ((!l_quiet)) && echoc :error: "Failed to create directory for $_UNINSTALL_GEN_FILENAME"
    return "$E_UNINSTALL_IO_ERR"
  fi

  if ! UninstallGenerator::private::write_header "$_UNINSTALL_GEN_FILENAME"; then
    _UNINSTALL_GEN_FILENAME=""
    ((!l_quiet)) && echoc :error: "Failed to write uninstall header to $_UNINSTALL_GEN_FILENAME"
    return "$E_UNINSTALL_IO_ERR"
  fi

  if [[ -n "${1:-}" ]]; then
    printf '%s\n\n' "$1" >> "$_UNINSTALL_GEN_FILENAME"
  fi

  TrapHooks::add 'UninstallGenerator::close' EXIT

  return 0
}

# @description Queues an uninstall command to be written to the uninstall script.
#   Steps are prepended so that within each flushed section they execute in LIFO
#   (reverse installation) order. No-ops if no uninstall session is active or step is empty.
#
# @arg $1 string Shell command line to add to the uninstall script.
#
# @exitcode 0 Step queued (or ignored if uninitialized/empty).
#
# @example
#   UninstallGenerator::add_step "deep_rm \"$XDG_CONFIG_HOME/app/config.toml\""
UninstallGenerator::add_step() {
  [[ -z "$_UNINSTALL_GEN_FILENAME" ]] && return 0
  [[ -z "${1:-}" ]] && return 0

  _UNINSTALL_GEN_STEPS=("$1" ${_UNINSTALL_GEN_STEPS[@]+"${_UNINSTALL_GEN_STEPS[@]}"})
  return 0
}

# @description Flushes all currently queued uninstall steps to the uninstall script,
#   optionally preceded by a `echoc :header:` section banner. No-ops if uninitialized
#   or if no steps are queued.
#
# @arg $1 string Optional section header title.
#
# @exitcode 0 Queued steps written and queue cleared.
# @exitcode 8 ($E_UNINSTALL_IO_ERR) Failed to append steps to the uninstall script.
#
# @example
#   UninstallGenerator::write_steps "Removing Application Files"
# shellcheck disable=SC2120
UninstallGenerator::write_steps() {
  [[ -z "$_UNINSTALL_GEN_FILENAME" ]] && return 0
  ((${#_UNINSTALL_GEN_STEPS[@]} == 0)) && return 0

  if ! {
    printf '\necho\n'
    if [[ -n "${1:-}" ]]; then
      printf 'echoc :header: "%s"\n' "$1"
    fi
    local l_line=""
    for l_line in "${_UNINSTALL_GEN_STEPS[@]}"; do
      printf '%s\n' "$l_line"
    done
  } >> "$_UNINSTALL_GEN_FILENAME"; then
    return "$E_UNINSTALL_IO_ERR"
  fi

  _UNINSTALL_GEN_STEPS=()
  _UNINSTALL_GEN_HAS_STEPS=1

  return 0
}

# @description Renames a file or directory and queues a step in the uninstall script
#   to reinstate it back to its original path upon uninstall.
#
# @arg $1 string Source path to rename.
# @arg $2 string Destination path.
#
# @exitcode 0 File/directory renamed and rollback step queued.
# @exitcode 3 ($E_UNINSTALL_USAGE) Missing source or destination argument.
# @exitcode 8 ($E_UNINSTALL_IO_ERR) Failed to rename the source path.
#
# @example
#   UninstallGenerator::rename "$HOME/.zshrc" "$HOME/.zshrc.bak"
UninstallGenerator::rename() {
  local l_src="${1-}"
  local l_dst="${2-}"

  if [[ -z "$l_src" || -z "$l_dst" ]]; then
    echoc :error: "UninstallGenerator::rename requires source and destination paths"
    return "$E_UNINSTALL_USAGE"
  fi

  if [[ ! -L "$l_src" && ! -e "$l_src" ]]; then
    # We're going to do nothing here. We do, however, want to write to uninstall so we're not exiting
    # echoc :error: "Source path does not exist: $l_src"
    # return "$E_UNINSTALL_IO_ERR"
    :
  else
    mkdir -p "$(dirname "$l_dst")" || return "$E_UNINSTALL_IO_ERR"
    mv "$l_src" "$l_dst" || return "$E_UNINSTALL_IO_ERR"
  fi

  local l_escaped_dst l_escaped_src
  printf -v l_escaped_dst '%q' "$l_dst"
  printf -v l_escaped_src '%q' "$l_src"

  UninstallGenerator::add_step "restore_renamed ${l_escaped_dst} ${l_escaped_src}"
  return 0
}

# @description Finalizes the uninstall script by flushing any remaining steps, appending
#   self-deletion and completion footer logic, and marking it executable (`chmod +x`).
#   If no steps were ever recorded, deletes the empty uninstall file instead.
#   Resets internal state so subsequent `EXIT` trap invocations safely no-op.
#
# @arg $1 string Optional completion message printed at the end of the uninstall script (default: `"Done"`).
#
# @exitcode 0 Uninstall script finalized (or removed if empty).
# @exitcode 8 ($E_UNINSTALL_IO_ERR) Failed to write footer or set executable permissions.
#
# @example
#   UninstallGenerator::close "Application uninstalled successfully"
UninstallGenerator::close() {
  [[ -z "$_UNINSTALL_GEN_FILENAME" ]] && return 0

  if ((${#_UNINSTALL_GEN_STEPS[@]} != 0)); then
    UninstallGenerator::write_steps || return $?
  fi

  if ((_UNINSTALL_GEN_HAS_STEPS)); then
    local l_done_msg="${1:-Done}"
    if ! {
      cat << 'EOF'

if [[ -f "${BASH_SOURCE[0]}" ]]; then
  rm -f "${BASH_SOURCE[0]}"
fi

echo
EOF
      printf 'echo "%s"\n' "$l_done_msg"
      cat << 'EOF'

if [[ "$(ps -p $PPID -o comm=)" == "zsh" ]]; then
  echo
  echo "Please logout and reload your shell or run 'exec zsh -l'"
fi
EOF
    } >> "$_UNINSTALL_GEN_FILENAME"; then
      return "$E_UNINSTALL_IO_ERR"
    fi

    if ! chmod +x "$_UNINSTALL_GEN_FILENAME"; then
      return "$E_UNINSTALL_IO_ERR"
    fi
  else
    rm -f "$_UNINSTALL_GEN_FILENAME"
  fi

  _UNINSTALL_GEN_FILENAME=""
  _UNINSTALL_GEN_STEPS=()
  _UNINSTALL_GEN_HAS_STEPS=0

  return 0
}
