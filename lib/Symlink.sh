# @file Symlink.sh
# @brief Safe symlink creation with automatic backups, permission hardening, and uninstall tracking.
# @description Provides `Symlink::create` to create symbolic links with `.orig` backup protection,
#   idempotent handling of existing identical links, broken-link cleanup, restrictive permission
#   enforcement, and automatic registration with `UninstallGenerator`.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "Error: ${BASH_SOURCE[0]} is a library and must be sourced, not executed." >&2
  exit 1
fi

[[ -n "${__SYMLINK_HELPER_SOURCED:-}" ]] && return 0
readonly __SYMLINK_HELPER_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

# ------------------------------------------------------------------------------
# Dependencies
# ------------------------------------------------------------------------------

source "$(dirname "${BASH_SOURCE[0]}")/Arguments.sh"
source "$(dirname "${BASH_SOURCE[0]}")/Echoc.sh"
source "$(dirname "${BASH_SOURCE[0]}")/UninstallGenerator.sh"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_SYMLINK_USAGE=3         # Unknown option or missing source/destination argument
readonly E_SYMLINK_NO_SOURCE=4     # Source file or directory does not exist
readonly E_SYMLINK_BACKUP_EXISTS=7 # Destination backup (.orig) already exists
readonly E_SYMLINK_IO_ERR=8        # Filesystem operation (rm, mv, mkdir, ln, chmod) failed

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Enforces restrictive owner-only permissions on the resolved symlink target
#   (`700` on directories plus recursive `u+rw,o-rwx`, or `u+rw,o-rwx` on files).
#
# @arg $1 string Canonical source path.
# @arg $2 string Canonical symlink destination path.
#
# @exitcode 0 Permissions updated successfully.
# @exitcode 8 ($E_SYMLINK_IO_ERR) Failed to resolve paths or update permissions.
Symlink::private::set_permissions() {
  local l_src="" l_target=""
  l_src=$(realpath "$1") || return "$E_SYMLINK_IO_ERR"
  l_target=$(realpath "$2") || return "$E_SYMLINK_IO_ERR"

  if [[ -d "$l_src" ]]; then
    chmod 700 "$l_target" || return "$E_SYMLINK_IO_ERR"
    chmod -HR u+rw,og-rwx "$l_target" || return "$E_SYMLINK_IO_ERR"
  else
    chmod u+rw,og-rwx "$l_target" || return "$E_SYMLINK_IO_ERR"
  fi

  return 0
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Safely creates a symbolic link from `<source>` to `<target>`.
#   - If `<target>` is already a symlink pointing to `<source>`, updates permissions and
#     records the uninstall step without recreating the link.
#   - If `<target>` is a broken symlink, removes it automatically.
#   - If `<target>` exists, moves it to `<target>.orig` (unless `--no-backup` is passed, in which
#     case it is deleted). Refuses to overwrite an existing `<target>.orig`.
#   - Records `delete_and_restore_orig "<target>"` via `UninstallGenerator::add_step`.
#
# @option --no-backup Delete an existing destination instead of moving it to `<target>.orig`.
# @option --skip-if-exists Do nothing and return 0 if `<target>` already exists (file, directory, or symlink).
# @option -q | --quiet Suppress informational status messages written to stdout.
# @option -- Stop option parsing; treat remaining arguments as `<source>` and `<target>`.
#
# @arg $1 string Source file or directory path.
# @arg $2 string Destination symlink path.
#
# @stdout Progress messages when moving, deleting, or creating links (unless -q/--quiet).
# @stderr Error messages when arguments are missing, source is absent, or `.orig` backup collides.
#
# @exitcode 0 Symlink created, already matched source, or skipped via `--skip-if-exists`.
# @exitcode 3 ($E_SYMLINK_USAGE) Unknown option or missing source/destination argument.
# @exitcode 4 ($E_SYMLINK_NO_SOURCE) Source file or directory does not exist.
# @exitcode 7 ($E_SYMLINK_BACKUP_EXISTS) Backup `<target>.orig` already exists.
# @exitcode 8 ($E_SYMLINK_IO_ERR) Filesystem operation failed.
#
# @example
#   Symlink::create "$DOTFILES_DIR/.zshrc" "$HOME/.zshrc"
#   Symlink::create --no-backup "$DOTFILES_DIR/bin/tool" "$HOME/.local/bin/tool"
Symlink::create() {
  local l_no_backup=0
  local l_skip_if_exists=0
  local l_quiet=0
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- ${l_norm_args[@]+"${l_norm_args[@]}"}

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --no-backup)
        l_no_backup=1
        shift
        ;;
      --skip-if-exists)
        l_skip_if_exists=1
        shift
        ;;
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
        return "$E_SYMLINK_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- ${l_positional_args[@]+"${l_positional_args[@]}"}

  local l_raw_src="${1-}"
  local l_raw_target="${2-}"

  if [[ -z "$l_raw_src" ]]; then
    echoc :error: "Source file/directory is missing"
    return "$E_SYMLINK_USAGE"
  fi
  if [[ -z "$l_raw_target" ]]; then
    echoc :error: "Destination file/directory is missing"
    return "$E_SYMLINK_USAGE"
  fi

  # Resolves a path to its canonical absolute form even if trailing components don't exist
  resolve_path() {
    local target="$1"

    # Make relative paths explicit using logical PWD
    [[ "$target" != /* ]] && target="$(pwd -L)/$target"

    # Normalize '.', '..', and duplicate slashes lexically without touching the filesystem
    local IFS='/'
    local -a parts=()
    local part
    for part in $target; do
      case "$part" in
        "" | ".") continue ;;
        "..")
          if ((${#parts[@]} > 0)); then
            unset 'parts[-1]'
          fi
          ;;
        *) parts+=("$part") ;;
      esac
    done

    # Reconstruct the normalized logical path
    printf '/%s\n' "${parts[*]}"
  }

  local l_src="" l_target=""
  l_src=$(resolve_path "$l_raw_src") || return "$E_SYMLINK_IO_ERR"
  l_target=$(resolve_path "$l_raw_target") || return "$E_SYMLINK_IO_ERR"

  if [[ ! -e "$l_src" ]]; then
    echoc :error: "Source file ${l_src} does not exist"
    return "$E_SYMLINK_NO_SOURCE"
  fi

  if ((l_skip_if_exists)) && [[ -L "$l_target" || -e "$l_target" ]]; then
    return 0
  fi

  if [[ -L "$l_target" || -e "$l_target" ]]; then
    if [[ -L "$l_target" && "$(readlink -f "$l_src")" == "$(readlink -f "$l_target")" ]]; then
      Symlink::private::set_permissions "$l_src" "$l_target" || return $?
      UninstallGenerator::add_step "delete_and_restore_orig \"$l_target\""
      ((!l_quiet)) && echo "Link $l_target already exists; skipping"
      return 0
    fi

    if [[ -L "$l_target" && ! -e "$l_target" ]]; then
      ((!l_quiet)) && echo "Deleting $l_target since it's a broken link"
      rm -rf "$l_target" || return "$E_SYMLINK_IO_ERR"
    else
      if ((l_no_backup)); then
        ((!l_quiet)) && echo "Deleting $l_target"
        rm -rf "$l_target" || return "$E_SYMLINK_IO_ERR"
      else
        if [[ -L "${l_target}.orig" || -e "${l_target}.orig" ]]; then
          echoc :error: "Backup ${l_target}.orig already exists; returning"
          return "$E_SYMLINK_BACKUP_EXISTS"
        fi

        ((!l_quiet)) && echo "Moving $l_target to ${l_target}.orig"
        mv "$l_target" "${l_target}.orig" || return "$E_SYMLINK_IO_ERR"
      fi
    fi
  fi

  ((!l_quiet)) && echo "Creating link from $l_src to $l_target"
  mkdir -p "$(dirname "$l_target")" || return "$E_SYMLINK_IO_ERR"
  ln -sn "$l_src" "$l_target" || return "$E_SYMLINK_IO_ERR"
  UninstallGenerator::add_step "delete_and_restore_orig \"$l_target\""

  Symlink::private::set_permissions "$l_src" "$l_target" || return $?

  return 0
}
