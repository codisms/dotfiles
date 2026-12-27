# @file Profile.sh
# @brief Managed shell profile snippet (`env` and `rc`) creation and symlinking helpers.
# @description Provides functions (Profile::*) to write or symlink environment and interactive
#   shell configuration snippets into `$XDG_CONFIG_HOME/profile/{env,rc}` and register them
#   with `UninstallGenerator`.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

[[ -n "${__PROFILE_HELPER_SOURCED:-}" ]] && return 0
readonly __PROFILE_HELPER_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Dependencies
# ------------------------------------------------------------------------------

source "$(dirname "${BASH_SOURCE[0]}")/Echoc.sh"
source "$(dirname "${BASH_SOURCE[0]}")/Symlink.sh"
source "$(dirname "${BASH_SOURCE[0]}")/UninstallGenerator.sh"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_PROFILE_USAGE=3     # Unknown option or missing required argument
readonly E_PROFILE_NO_SOURCE=4 # Source profile file does not exist
readonly E_PROFILE_IO_ERR=8    # Failed to create directory or write profile snippet

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Generates a unique filename identifier using `uuidgen` or `/proc/sys/kernel/random/uuid`.
#
# @arg $1 string Name of the destination variable (passed by reference).
#
# @exitcode 0 Unique ID generated and assigned.
# @exitcode 8 ($E_PROFILE_IO_ERR) Unable to generate a unique ID.
Profile::private::generate_id() {
  local -n _profile_o_id="$1"

  if command -v uuidgen > /dev/null 2>&1; then
    _profile_o_id=$(uuidgen) || return "$E_PROFILE_IO_ERR"
    return 0
  elif [[ -r /proc/sys/kernel/random/uuid ]]; then
    _profile_o_id=$(< /proc/sys/kernel/random/uuid) || return "$E_PROFILE_IO_ERR"
    return 0
  fi

  return "$E_PROFILE_IO_ERR"
}

# @description Shared implementation for writing a profile snippet file into
#   `$XDG_CONFIG_HOME/profile/<subdir>` and recording a `deep_rm` uninstall step.
#
# @arg $1 string Subdirectory name (`env` or `rc`).
# @arg $@ any Function options (`-q`/`--quiet`, `--`) followed by `<text>` and optional `[filename]`.
#
# @exitcode 0 Profile snippet written successfully.
# @exitcode 3 ($E_PROFILE_USAGE) Unknown option or missing text argument.
# @exitcode 8 ($E_PROFILE_IO_ERR) Failed to create directory or write snippet file.
Profile::private::add_file() {
  local l_subdir="$1"
  shift

  local l_quiet=0
  local l_positional_args=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -q | --quiet)
        l_quiet=1
        shift
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        if [[ ${#l_positional_args[@]} -ge 1 ]]; then
          l_positional_args+=("$1")
          shift
        else
          echoc :error: "Unknown option: $1"
          return "$E_PROFILE_USAGE"
        fi
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- ${l_positional_args[@]+"${l_positional_args[@]}"}

  local l_text="${1-}"
  local l_filename="${2-}"

  if [[ -z "$l_text" ]]; then
    echoc :error: "Missing text to output"
    return "$E_PROFILE_USAGE"
  fi

  if [[ -z "$l_filename" ]]; then
    if ! Profile::private::generate_id l_filename; then
      echoc :error: "Failed to generate unique profile filename"
      return "$E_PROFILE_IO_ERR"
    fi
  fi

  local l_target_dir="${XDG_CONFIG_HOME:-$HOME/.config}/profile/${l_subdir}"
  mkdir -p "$l_target_dir" || return "$E_PROFILE_IO_ERR"

  local l_target_file="${l_target_dir}/${l_filename}"
  ((!l_quiet)) && echo "Creating file ${l_filename}"

  if ! printf '%s\n' "$l_text" > "$l_target_file"; then
    echoc :error: "Failed to write profile file: ${l_target_file}"
    return "$E_PROFILE_IO_ERR"
  fi

  UninstallGenerator::add_step "deep_rm \"${l_target_file}\""
  return 0
}

# @description Shared implementation for symlinking a file into `$XDG_CONFIG_HOME/profile/<subdir>`
#   via `Symlink::create --no-backup`.
#
# @arg $1 string Subdirectory name (`env` or `rc`).
# @arg $@ any Function options (`-q`/`--quiet`, `--`) followed by `<source>` and optional `[target_name]`.
#
# @exitcode 0 Symlink created successfully.
# @exitcode 3 ($E_PROFILE_USAGE) Unknown option or missing source file argument.
# @exitcode 4 ($E_PROFILE_NO_SOURCE) Source file does not exist.
# @exitcode 8 ($E_PROFILE_IO_ERR) Failed to resolve path, create directory, or link file.
Profile::private::add_symlink() {
  local l_subdir="$1"
  shift

  local l_quiet=0
  local l_positional_args=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -q | --quiet)
        l_quiet=1
        shift
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        echoc :error: "Unknown option: $1"
        return "$E_PROFILE_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- ${l_positional_args[@]+"${l_positional_args[@]}"}

  local l_raw_src="${1-}"
  local l_target_name="${2-}"

  if [[ -z "$l_raw_src" ]]; then
    echoc :error: "Source profile file is missing"
    return "$E_PROFILE_USAGE"
  fi

  if [[ ! -e "$l_raw_src" ]]; then
    echoc :error: "Target profile file or directory does not exist: $l_raw_src"
    return "$E_PROFILE_NO_SOURCE"
  fi

  local l_src=""
  l_src=$(realpath "$l_raw_src") || return "$E_PROFILE_IO_ERR"

  if [[ ! -e "$l_src" ]]; then
    echoc :error: "Target profile file or directory does not exist: $l_src"
    return "$E_PROFILE_NO_SOURCE"
  fi

  local l_target_dir="$XDG_CONFIG_HOME/profile/${l_subdir}"
  mkdir -p "$l_target_dir" || return "$E_PROFILE_IO_ERR"

  local l_target=""
  if [[ -z "$l_target_name" ]]; then
    local l_base=""
    l_base=$(basename "$l_src") || return "$E_PROFILE_IO_ERR"
    l_target="${l_target_dir}/${l_base}"
  else
    l_target="${l_target_dir}/${l_target_name}"
  fi

  local l_quiet_opt=()
  ((l_quiet)) && l_quiet_opt=(-q)

  Symlink::create --no-backup "${l_quiet_opt[@]}" "$l_src" "$l_target" || return $?
  return 0
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Writes a shell snippet file into `$XDG_CONFIG_HOME/profile/env` and registers
#   its removal with `UninstallGenerator`. Generates a UUID filename if none is specified.
#
# @option -q | --quiet Suppress informational output written to stdout.
# @option -- Stop option parsing; treat remaining arguments as `<text>` and `[filename]`.
#
# @arg $1 string Shell snippet text to write.
# @arg $2 string Optional destination filename inside `$XDG_CONFIG_HOME/profile/env` (defaults to UUID).
#
# @stdout Status message indicating the filename created (unless -q/--quiet).
# @stderr Diagnostic error message if text is missing or file creation fails.
#
# @exitcode 0 Environment snippet written successfully.
# @exitcode 3 ($E_PROFILE_USAGE) Unknown option or missing text argument.
# @exitcode 8 ($E_PROFILE_IO_ERR) Failed to create directory or write snippet file.
#
# @example
#   Profile::add_env 'export EDITOR="vim"' "10.editor.sh"
Profile::add_env() {
  Profile::private::add_file "env" "$@"
}

# @description Symlinks an existing shell file into `$XDG_CONFIG_HOME/profile/env` using
#   `Symlink::create --no-backup`.
#
# @option -q | --quiet Suppress informational output written to stdout.
# @option -- Stop option parsing; treat remaining arguments as `<source>` and `[target_name]`.
#
# @arg $1 string Path to the source file to symlink.
# @arg $2 string Optional destination filename inside `$XDG_CONFIG_HOME/profile/env` (defaults to source basename).
#
# @stdout Symlink creation status output (unless -q/--quiet).
# @stderr Diagnostic error message if source is missing or symlink creation fails.
#
# @exitcode 0 Environment symlink created successfully.
# @exitcode 3 ($E_PROFILE_USAGE) Unknown option or missing source argument.
# @exitcode 4 ($E_PROFILE_NO_SOURCE) Source file does not exist.
# @exitcode 8 ($E_PROFILE_IO_ERR) Filesystem operation failed.
#
# @example
#   Profile::add_env_symlink "$DOTFILES/env/01.homebrew.sh"
Profile::add_env_symlink() {
  Profile::private::add_symlink "env" "$@"
}

# @description Writes an interactive shell snippet file into `$XDG_CONFIG_HOME/profile/rc` and
#   registers its removal with `UninstallGenerator`. Generates a UUID filename if none is specified.
#
# @option -q | --quiet Suppress informational output written to stdout.
# @option -- Stop option parsing; treat remaining arguments as `<text>` and `[filename]`.
#
# @arg $1 string Shell snippet text to write.
# @arg $2 string Optional destination filename inside `$XDG_CONFIG_HOME/profile/rc` (defaults to UUID).
#
# @stdout Status message indicating the filename created (unless -q/--quiet).
# @stderr Diagnostic error message if text is missing or file creation fails.
#
# @exitcode 0 RC snippet written successfully.
# @exitcode 3 ($E_PROFILE_USAGE) Unknown option or missing text argument.
# @exitcode 8 ($E_PROFILE_IO_ERR) Failed to create directory or write snippet file.
#
# @example
#   Profile::add_rc 'alias ll="ls -la"' "20.aliases.sh"
Profile::add_rc() {
  Profile::private::add_file "rc" "$@"
}

# @description Symlinks an existing interactive shell file into `$XDG_CONFIG_HOME/profile/rc`
#   using `Symlink::create --no-backup`.
#
# @option -q | --quiet Suppress informational output written to stdout.
# @option -- Stop option parsing; treat remaining arguments as `<source>` and `[target_name]`.
#
# @arg $1 string Path to the source file to symlink.
# @arg $2 string Optional destination filename inside `$XDG_CONFIG_HOME/profile/rc` (defaults to source basename).
#
# @stdout Symlink creation status output (unless -q/--quiet).
# @stderr Diagnostic error message if source is missing or symlink creation fails.
#
# @exitcode 0 RC symlink created successfully.
# @exitcode 3 ($E_PROFILE_USAGE) Unknown option or missing source argument.
# @exitcode 4 ($E_PROFILE_NO_SOURCE) Source file does not exist.
# @exitcode 8 ($E_PROFILE_IO_ERR) Filesystem operation failed.
#
# @example
#   Profile::add_rc_symlink "$DOTFILES/rc/50.nvm.sh" "50.node.sh"
Profile::add_rc_symlink() {
  Profile::private::add_symlink "rc" "$@"
}
