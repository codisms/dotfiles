# @file Plist.sh
# @brief macOS property list (.plist) manipulation helpers wrapping PlistBuddy.
# @description Provides functions (Plist::*) to read, create, update, delete, inspect keys,
#   and dump entries, dictionaries, and arrays in macOS property list files via /usr/libexec/PlistBuddy.
# shellcheck shell=bash

[[ -n "${__PLIST_SOURCED:-}" ]] && return 0
readonly __PLIST_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

if [[ "$OSTYPE" != "darwin"* ]]; then
  [[ -n "${VERBOSE:-}" ]] && echo "Skipped loading; did not detect Darwin"
  return 0
fi

# ------------------------------------------------------------------------------
# Dependencies
# ------------------------------------------------------------------------------

source "$(dirname "${BASH_SOURCE[0]}")/../Arguments.sh"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_PLIST_NOT_FOUND=1     # Key or element does not exist in the plist
readonly E_PLIST_USAGE=3         # Unknown option, missing argument, or invalid variable name
readonly E_PLIST_NO_FILE=4       # Plist file does not exist
readonly E_PLIST_INVALID_TYPE=5  # Unsupported plist data type
readonly E_PLIST_INVALID_VALUE=6 # Value does not match the specified plist type
readonly E_PLIST_EXISTS=7        # Key or container already exists
readonly E_PLIST_CMD_ERR=8       # PlistBuddy failed to read, parse, or modify the plist
readonly E_PLIST_TYPE_MISMATCH=9 # Value cannot be mapped to the existing key's plist type

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Checks whether privilege escalation is requested (`l_sudo=1`) and the `sudo`
#   command is available on the system.
#
# @exitcode 0 `l_sudo` is non-zero and `sudo` is available.
# @exitcode 1 `l_sudo` is zero/unset or `sudo` is not installed.
Plist::private::use_sudo() {
  ((${l_sudo:-0})) && [[ -z "${__PLIST_NO_SUDO:-}" ]] && command -v sudo > /dev/null 2>&1
}

# @description Executes /usr/libexec/PlistBuddy, prepending `sudo` when `l_sudo=1`
#   and the `sudo` command is available on the system.
Plist::private::buddy() {
  if Plist::private::use_sudo; then
    sudo /usr/libexec/PlistBuddy "$@"
  else
    /usr/libexec/PlistBuddy "$@"
  fi
}

# @description Internal helper to execute PlistBuddy write commands while filtering out
#   its "File Doesn't Exist, Will Create:" notice and mapping errors to E_PLIST_* codes.
Plist::private::buddy_write() {
  local l_out l_rc=0
  l_out=$(Plist::private::buddy "$@" 2>&1) || l_rc=$?
  if [[ -n "$l_out" ]] && ((!${l_quiet:-0})); then
    printf '%s\n' "$l_out" | command grep -v "^File Doesn't Exist, Will Create:" >&2 || true
  fi
  if [[ "$l_out" == *"Unrecognized Date Format"* ]]; then
    return "$E_PLIST_INVALID_VALUE"
  fi
  if ((l_rc != 0)); then
    if [[ "$l_out" == *"Entry Already Exists"* ]]; then
      return "$E_PLIST_EXISTS"
    elif [[ "$l_out" == *"Does Not Exist"* ]]; then
      return "$E_PLIST_NOT_FOUND"
    fi
    return "$E_PLIST_CMD_ERR"
  fi
  return 0
}

# @description Validates that a string is a safe Bash variable identifier for nameref binding
#   and does not collide with internal local variable prefixes (_o_ or l_).
Plist::private::valid_var_name() {
  local l_name="$1"
  [[ "$l_name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]] || return 1
  [[ "$l_name" != _o_* && "$l_name" != l_* ]] || return 1
  return 0
}

# @description Validates and normalizes a scalar value against a target plist type
#   (string, bool, integer, real, date, data). Prints the normalized value to stdout.
Plist::private::map_value_to_type() {
  local l_target_type="$1"
  local l_val="$2"

  case "$l_target_type" in
    bool)
      local l_lower="${l_val,,}"
      if [[ "$l_lower" =~ ^(true|1|yes)$ ]]; then
        printf 'true\n'
        return 0
      elif [[ "$l_lower" =~ ^(false|0|no)$ ]]; then
        printf 'false\n'
        return 0
      fi
      return 1
      ;;
    integer)
      [[ "$l_val" =~ ^[+-]?[0-9]+$ ]] || return 1
      printf '%s\n' "$l_val"
      return 0
      ;;
    real)
      [[ "$l_val" =~ ^[+-]?([0-9]+([.][0-9]*)?|[.][0-9]+)$ ]] || return 1
      printf '%s\n' "$l_val"
      return 0
      ;;
    date)
      local l_input_dt=""
      if [[ "$l_val" =~ ^[0-9]{2}/[0-9]{2}/[0-9]{4}\ [0-9]{2}:[0-9]{2}:[0-9]{2}$ ]]; then
        l_input_dt="$l_val"
      elif [[ "$l_val" =~ ^[0-9]{2}/[0-9]{2}/[0-9]{4}$ ]]; then
        l_input_dt="${l_val} 00:00:00"
      else
        return 1
      fi

      # Verify calendar validity (e.g. reject 02/30/2026 or 13/01/2026)
      local l_check_dt=""
      l_check_dt=$(/bin/date -j -f "%m/%d/%Y %H:%M:%S" "$l_input_dt" '+%m/%d/%Y %H:%M:%S' 2> /dev/null) || return 1
      [[ "$l_check_dt" == "$l_input_dt" ]] || return 1

      # Format as "Wed Dec 09 06:40:00 PST 2026" for PlistBuddy
      local l_norm_date=""
      l_norm_date=$(/bin/date -j -f "%m/%d/%Y %H:%M:%S" "$l_input_dt" '+%a %b %d %H:%M:%S %Z %Y' 2> /dev/null) || return 1
      printf '%s\n' "$l_norm_date"
      return 0
      ;;
    string)
      printf '%s\n' "$l_val"
      return 0
      ;;
    data)
      return 1 # We can't set data
      ;;
    *)
      return 1
      ;;
  esac
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Reads a value and/or type for a given key from a macOS property list (.plist) file
#   using PlistBuddy. Prints the value to stdout unless a nameref variable is passed via -t or -v.
#
# @option -q | --quiet Suppress error messages written to stderr.
# @option --sudo Run PlistBuddy with sudo if available on the system.
# @option -t | --type <var> Store the key's plist type (string, bool, integer, real, date, data, dict, array) in <var>.
# @option -v | --value <var> Store the key's value in <var>.
#
# @arg $1 string Path to the .plist file.
# @arg $2 string Key path to extract (leading ':' is optional, e.g. "CFBundleIdentifier" or ":CFBundleIdentifier").
#
# @stdout The extracted plist value if neither -t nor -v is specified.
# @stderr Diagnostic error message on failure (unless -q/--quiet is passed).
#
# @exitcode 0 Key was found and value/type retrieved.
# @exitcode 1 ($E_PLIST_NOT_FOUND) Key does not exist in the plist.
# @exitcode 3 ($E_PLIST_USAGE) Unknown option, missing argument, or invalid nameref variable name.
# @exitcode 4 ($E_PLIST_NO_FILE) Plist file not found.
# @exitcode 8 ($E_PLIST_CMD_ERR) PlistBuddy failed to read or parse the plist file.
#
# @example
#   bundle_id=$(Plist::get -q "/Applications/Safari.app/Contents/Info.plist" CFBundleIdentifier)
#   Plist::get --sudo "/Library/Preferences/com.apple.TimeMachine.plist" "AutoBackup" -t key_type -v key_val
Plist::get() {
  local l_quiet=0
  local l_sudo=0
  local l_out_type_var=""
  local l_out_value_var=""
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- "${l_norm_args[@]}"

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
      --sudo)
        l_sudo=1
        shift
        ;;
      -t | --type)
        Arguments::get_value "${l_quiet_opt[@]}" -v l_out_type_var -- "$1" "${2-}" || return "$E_PLIST_USAGE"
        shift 2
        ;;
      -v | --value)
        Arguments::get_value "${l_quiet_opt[@]}" -v l_out_value_var -- "$1" "${2-}" || return "$E_PLIST_USAGE"
        shift 2
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        ((!l_quiet)) && echo "Unknown option: $1" >&2
        return "$E_PLIST_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- "${l_positional_args[@]}"

  if [[ -n "$l_out_type_var" ]] && ! Plist::private::valid_var_name "$l_out_type_var"; then
    ((!l_quiet)) && echo "Invalid type variable name: $l_out_type_var" >&2
    return "$E_PLIST_USAGE"
  fi

  if [[ -n "$l_out_value_var" ]] && ! Plist::private::valid_var_name "$l_out_value_var"; then
    ((!l_quiet)) && echo "Invalid value variable name: $l_out_value_var" >&2
    return "$E_PLIST_USAGE"
  fi

  local _o_type _o_value
  [[ -n "$l_out_type_var" ]] && local -n _o_type="$l_out_type_var"
  [[ -n "$l_out_value_var" ]] && local -n _o_value="$l_out_value_var"

  local l_plist_file="${1-}"
  local l_key="${2-}"

  if [[ -z "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Plist filename is missing" >&2
    return "$E_PLIST_USAGE"
  fi

  if [[ -z "$l_key" ]]; then
    ((!l_quiet)) && echo "Plist key is missing" >&2
    return "$E_PLIST_USAGE"
  fi

  if Plist::private::use_sudo; then
    if ! sudo test -f "$l_plist_file"; then
      ((!l_quiet)) && echo "Plist file not found: $l_plist_file" >&2
      return "$E_PLIST_NO_FILE"
    fi
  elif [[ ! -f "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Plist file not found: $l_plist_file" >&2
    return "$E_PLIST_NO_FILE"
  fi

  [[ "$l_key" != :* ]] && l_key=":$l_key"

  local l_value
  if ! l_value=$(Plist::private::buddy -c "Print $l_key" "$l_plist_file" 2>&1); then
    if [[ "$l_value" == *"Does Not Exist"* ]]; then
      return "$E_PLIST_NOT_FOUND"
    fi
    ((!l_quiet)) && printf '%s\n' "$l_value" >&2
    return "$E_PLIST_CMD_ERR"
  fi

  if [[ -n "$l_out_type_var" ]]; then
    local l_xml l_raw_tag="" l_type l_line
    if ! l_xml=$(Plist::private::buddy -x -c "Print $l_key" "$l_plist_file" 2>&1); then
      ((!l_quiet)) && printf '%s\n' "$l_xml" >&2
      return "$E_PLIST_CMD_ERR"
    fi

    while IFS= read -r l_line; do
      l_line="${l_line#"${l_line%%[![:space:]]*}"}"
      if [[ "$l_line" =~ ^\<(string|integer|real|true|false|date|data|dict|array)([[:space:]/\>]|$) ]]; then
        l_raw_tag="${BASH_REMATCH[1]}"
        break
      fi
    done <<< "$l_xml"

    case "$l_raw_tag" in
      true | false) l_type="bool" ;;
      *) l_type="$l_raw_tag" ;;
    esac

    _o_type="$l_type"
  fi

  if [[ -n "$l_out_value_var" ]]; then
    _o_value="$l_value"
  fi

  if [[ -z "$l_out_type_var" && -z "$l_out_value_var" ]]; then
    printf '%s\n' "$l_value"
  fi

  return 0
}

# @description Creates or updates a key, dictionary, or array in a macOS property list (.plist) file.
#   Creates the plist file and parent directories automatically if they do not exist.
#   Validates boolean, numeric, and date values before writing, and verifies type compatibility
#   when updating an existing key.
#
# @option -q | --quiet Suppress error messages written to stderr.
# @option --sudo Run PlistBuddy (and directory creation) with sudo if available on the system.
#
# @arg $1 string Path to the .plist file.
# @arg $2 string Key path (e.g., "my_key", "dict:subkey", or "array:" to append an element).
# @arg $3 string Value type: string, bool|boolean, integer|int, real|double|float|decimal, date, dict, or array.
# @arg $4 any Value to assign (not required when $3 is "dict" or "array").
#
# @stderr Diagnostic error message if arguments are missing or validation/write fails (unless -q/--quiet is passed).
#
# @exitcode 0 Key or container created/updated successfully (or already matched target value).
# @exitcode 1 ($E_PLIST_NOT_FOUND) Parent container in key path does not exist.
# @exitcode 3 ($E_PLIST_USAGE) Unknown option or missing required arguments.
# @exitcode 5 ($E_PLIST_INVALID_TYPE) Unsupported plist data type.
# @exitcode 6 ($E_PLIST_INVALID_VALUE) Value does not match the specified plist type.
# @exitcode 7 ($E_PLIST_EXISTS) Dictionary or array already exists.
# @exitcode 8 ($E_PLIST_CMD_ERR) PlistBuddy failed to write to the plist file.
# @exitcode 9 ($E_PLIST_TYPE_MISMATCH) Value cannot be mapped to the existing key's plist type.
#
# @example
#   Plist::set --sudo "/Library/Preferences/com.example.app.plist" "Enabled" bool true
#   Plist::set -q "/tmp/app.plist" "Items" array
#   Plist::set "/tmp/app.plist" "Items:" string "FirstEntry"
Plist::set() {
  local l_quiet=0
  local l_sudo=0
  local l_positional_args=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -q | --quiet)
        l_quiet=1
        shift
        ;;
      --sudo)
        l_sudo=1
        shift
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        if [[ ${#l_positional_args[@]} -eq 3 ]]; then
          l_positional_args+=("$1")
          shift
        else
          ((!l_quiet)) && echo "Unknown option: $1" >&2
          return "$E_PLIST_USAGE"
        fi
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- "${l_positional_args[@]}"

  local l_plist_file="${1-}"
  local l_key="${2-}"
  local l_key_type="${3-}"
  local l_key_value="${4-}"

  if [[ -z "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Filename is missing" >&2
    return "$E_PLIST_USAGE"
  fi

  if [[ -z "$l_key" ]]; then
    ((!l_quiet)) && echo "KEY is missing" >&2
    return "$E_PLIST_USAGE"
  fi
  [[ "$l_key" != :* ]] && l_key=":$l_key"

  if [[ -z "$l_key_type" ]]; then
    ((!l_quiet)) && echo "Missing type" >&2
    return "$E_PLIST_USAGE"
  fi

  local l_sudo_cmd=()
  local l_sudo_opt=()
  if Plist::private::use_sudo; then
    l_sudo_cmd=(sudo)
    l_sudo_opt=(--sudo)
  fi

  if [[ "$l_key_type" =~ ^(dict|array)$ ]]; then
    "${l_sudo_cmd[@]}" mkdir -p "$(dirname "$l_plist_file")"
    Plist::private::buddy_write -c "Add $l_key $l_key_type" "$l_plist_file"
    return $?
  fi

  if [[ $# -lt 4 ]]; then
    ((!l_quiet)) && echo "Missing value" >&2
    return "$E_PLIST_USAGE"
  fi

  case "$l_key_type" in
    bool | boolean) l_key_type=bool ;;
    string) ;;
    real | double | float | decimal) l_key_type=real ;;
    integer | int) l_key_type=integer ;;
    date) l_key_type="date" ;;
    # data) ;;
    *)
      ((!l_quiet)) && echo "Invalid KEY type '${l_key_type}' specified" >&2
      return "$E_PLIST_INVALID_TYPE"
      ;;
  esac

  if ! l_key_value=$(Plist::private::map_value_to_type "$l_key_type" "$l_key_value"); then
    ((!l_quiet)) && echo "Invalid value of '${4-}' for type '${l_key_type}'" >&2
    return "$E_PLIST_INVALID_VALUE"
  fi

  "${l_sudo_cmd[@]}" mkdir -p "$(dirname "$l_plist_file")"

  # Array append path (e.g. ":items:") always uses Add
  if [[ "$l_key" == :*: ]]; then
    Plist::private::buddy_write -c "Add $l_key $l_key_type '$l_key_value'" "$l_plist_file"
    return $?
  fi

  local out_cur_type="" out_cur_val="" l_get_rc=0
  Plist::get -q "${l_sudo_opt[@]}" -t out_cur_type -v out_cur_val "$l_plist_file" "$l_key" || l_get_rc=$?

  if ((l_get_rc == 0)); then
    if [[ "$out_cur_type" != "$l_key_type" ]]; then
      if ! l_key_value=$(Plist::private::map_value_to_type "$out_cur_type" "$l_key_value"); then
        ((!l_quiet)) && echo "Cannot set value of type '${l_key_type}' on existing '${out_cur_type}' key '${l_key}'" >&2
        return "$E_PLIST_TYPE_MISMATCH"
      fi
    fi

    if [[ "$out_cur_val" == "$l_key_value" ]]; then
      return 0
    fi

    Plist::private::buddy_write -c "Set $l_key '$l_key_value'" "$l_plist_file"
    return $?
  elif ((l_get_rc != E_PLIST_NOT_FOUND && l_get_rc != E_PLIST_NO_FILE)); then
    return "$l_get_rc"
  fi

  Plist::private::buddy_write -c "Add $l_key $l_key_type '$l_key_value'" "$l_plist_file"
  return $?
}

# @description Deletes a key, dictionary entry, or array index from a macOS property list (.plist) file.
#
# @option -q | --quiet Suppress error messages written to stderr when arguments, files, or keys are missing.
# @option --sudo Run PlistBuddy with sudo if available on the system.
#
# @arg $1 string Path to the .plist file.
# @arg $2 string Key path to delete (leading ':' is optional, e.g. "test_key" or "test_array:1").
#
# @stderr Error message if filename/key is missing or PlistBuddy fails (unless -q/--quiet is passed).
#
# @exitcode 0 Key deleted successfully.
# @exitcode 1 ($E_PLIST_NOT_FOUND) Key does not exist in the plist.
# @exitcode 3 ($E_PLIST_USAGE) Unknown option or missing filename/key argument.
# @exitcode 4 ($E_PLIST_NO_FILE) Plist file not found.
# @exitcode 8 ($E_PLIST_CMD_ERR) PlistBuddy failed to read or modify the plist file.
#
# @example
#   Plist::delete -q "/tmp/app.plist" "ObsoleteKey" || true
#   Plist::delete --sudo "/Library/Preferences/com.example.app.plist" "ObsoleteKey"
Plist::delete() {
  local l_quiet=0
  local l_sudo=0
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- "${l_norm_args[@]}"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -q | --quiet)
        l_quiet=1
        shift
        ;;
      --sudo)
        l_sudo=1
        shift
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        ((!l_quiet)) && echo "Unknown option: $1" >&2
        return "$E_PLIST_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- "${l_positional_args[@]}"

  local l_plist_file="${1-}"
  local l_key="${2-}"

  if [[ -z "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Filename is missing" >&2
    return "$E_PLIST_USAGE"
  fi

  if [[ -z "$l_key" ]]; then
    ((!l_quiet)) && echo "KEY is missing" >&2
    return "$E_PLIST_USAGE"
  fi
  [[ "$l_key" != :* ]] && l_key=":$l_key"

  if Plist::private::use_sudo; then
    if ! sudo test -f "$l_plist_file"; then
      ((!l_quiet)) && echo "Plist file not found: $l_plist_file" >&2
      return "$E_PLIST_NO_FILE"
    fi
  elif [[ ! -f "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Plist file not found: $l_plist_file" >&2
    return "$E_PLIST_NO_FILE"
  fi

  local l_out l_rc=0
  l_out=$(Plist::private::buddy -c "Delete $l_key" "$l_plist_file" 2>&1) || l_rc=$?
  if ((l_rc != 0)); then
    ((!l_quiet)) && [[ -n "$l_out" ]] && printf '%s\n' "$l_out" >&2
    if [[ "$l_out" == *"Does Not Exist"* ]]; then
      return "$E_PLIST_NOT_FOUND"
    fi
    return "$E_PLIST_CMD_ERR"
  fi

  return 0
}

# @description Prints the entire contents of a macOS property list (.plist) file in human-readable
#   or XML format.
#
# @option -q | --quiet Suppress error messages written to stderr.
# @option --sudo Run PlistBuddy with sudo if available on the system.
# @option -x | --xml Output the plist contents as raw XML instead of PlistBuddy's indented format.
#
# @arg $1 string Path to the .plist file.
#
# @stdout Formatted plist contents.
# @stderr Error message if the filename argument is missing, file does not exist, or PlistBuddy fails (unless -q/--quiet is passed).
#
# @exitcode 0 Plist printed successfully.
# @exitcode 3 ($E_PLIST_USAGE) Unknown option or missing filename argument.
# @exitcode 4 ($E_PLIST_NO_FILE) Plist file not found.
# @exitcode 8 ($E_PLIST_CMD_ERR) PlistBuddy failed to read or parse the plist file.
#
# @example
#   Plist::print --xml "/Applications/Safari.app/Contents/Info.plist"
#   Plist::print --sudo "/Library/Preferences/com.apple.TimeMachine.plist"
Plist::print() {
  local l_quiet=0
  local l_sudo=0
  local l_output_xml_arg=""
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- "${l_norm_args[@]}"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -q | --quiet)
        l_quiet=1
        shift
        ;;
      --sudo)
        l_sudo=1
        shift
        ;;
      --xml | -x)
        l_output_xml_arg="-x"
        shift
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        ((!l_quiet)) && echo "Unknown option: $1" >&2
        return "$E_PLIST_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- "${l_positional_args[@]}"

  local l_plist_file="${1-}"

  if [[ -z "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Filename is missing" >&2
    return "$E_PLIST_USAGE"
  fi

  if Plist::private::use_sudo; then
    if ! sudo test -f "$l_plist_file"; then
      ((!l_quiet)) && echo "Plist file not found: $l_plist_file" >&2
      return "$E_PLIST_NO_FILE"
    fi
  elif [[ ! -f "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Plist file not found: $l_plist_file" >&2
    return "$E_PLIST_NO_FILE"
  fi

  local l_out l_rc=0
  l_out=$(Plist::private::buddy ${l_output_xml_arg:+"$l_output_xml_arg"} -c "Print" "$l_plist_file" 2>&1) || l_rc=$?
  if ((l_rc != 0)); then
    ((!l_quiet)) && [[ -n "$l_out" ]] && printf '%s\n' "$l_out" >&2
    return "$E_PLIST_CMD_ERR"
  fi

  printf '%s\n' "$l_out"
  return 0
}

# @description Alias for Plist::print. Prints the entire contents of a macOS property list (.plist) file.
#
# @option -q | --quiet Suppress error messages written to stderr.
# @option --sudo Run PlistBuddy with sudo if available on the system.
# @option -x | --xml Output the plist contents as raw XML instead of PlistBuddy's indented format.
#
# @arg $1 string Path to the .plist file.
#
# @stdout Formatted plist contents.
# @stderr Error message on failure (unless -q/--quiet is passed).
#
# @exitcode 0 Plist printed successfully.
# @exitcode 3 ($E_PLIST_USAGE) Unknown option or missing filename argument.
# @exitcode 4 ($E_PLIST_NO_FILE) Plist file not found.
# @exitcode 8 ($E_PLIST_CMD_ERR) PlistBuddy failed to read or parse the plist file.
#
# @example
#   Plist::dump "/Applications/Safari.app/Contents/Info.plist" --xml
#   Plist::dump --sudo "/Library/Preferences/com.apple.TimeMachine.plist" --xml
Plist::dump() {
  Plist::print "$@"
  return $?
}

# @description Lists the immediate keys of a dictionary in a macOS property list (.plist) file.
#   Defaults to the root dictionary if no key path is specified. Prints keys one per line to stdout
#   unless an array nameref variable is passed via -a / --array.
#
# @option -q | --quiet Suppress error messages written to stderr.
# @option --sudo Run PlistBuddy with sudo if available on the system.
# @option -a | --array <var> Store the keys in indexed array variable <var> instead of printing to stdout.
#
# @arg $1 string Path to the .plist file.
# @arg $2 string Optional key path to a nested dictionary (leading ':' is optional, defaults to root ":").
#
# @stdout Newline-delimited dictionary keys (unless -a/--array is specified).
# @stderr Diagnostic error message on failure (unless -q/--quiet is passed).
#
# @exitcode 0 Dictionary keys retrieved successfully (may be empty if dictionary has no keys).
# @exitcode 1 ($E_PLIST_NOT_FOUND) Target dictionary key path does not exist.
# @exitcode 3 ($E_PLIST_USAGE) Unknown option, missing filename, or invalid array variable name.
# @exitcode 4 ($E_PLIST_NO_FILE) Plist file not found.
# @exitcode 8 ($E_PLIST_CMD_ERR) PlistBuddy failed to read or parse the plist file.
# @exitcode 9 ($E_PLIST_TYPE_MISMATCH) Target key is not a dictionary.
#
# @example
#   Plist::keys "/tmp/app.plist" "UserSettings"
#   Plist::keys --sudo -a keys_arr "/Library/Preferences/com.example.app.plist"
Plist::keys() {
  local l_quiet=0
  local l_sudo=0
  local l_array_var=""
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- "${l_norm_args[@]}"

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
      --sudo)
        l_sudo=1
        shift
        ;;
      -a | --array)
        Arguments::get_value "${l_quiet_opt[@]}" -v l_array_var -- "$1" "${2-}" || return "$E_PLIST_USAGE"
        shift 2
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        ((!l_quiet)) && echo "Unknown option: $1" >&2
        return "$E_PLIST_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- "${l_positional_args[@]}"

  if [[ -n "$l_array_var" ]] && ! Plist::private::valid_var_name "$l_array_var"; then
    ((!l_quiet)) && echo "Invalid array variable name: $l_array_var" >&2
    return "$E_PLIST_USAGE"
  fi

  local _o_array
  [[ -n "$l_array_var" ]] && local -n _o_array="$l_array_var"

  local l_plist_file="${1-}"
  local l_key="${2-:}"

  if [[ -z "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Plist filename is missing" >&2
    return "$E_PLIST_USAGE"
  fi

  if Plist::private::use_sudo; then
    if ! sudo test -f "$l_plist_file"; then
      ((!l_quiet)) && echo "Plist file not found: $l_plist_file" >&2
      return "$E_PLIST_NO_FILE"
    fi
  elif [[ ! -f "$l_plist_file" ]]; then
    ((!l_quiet)) && echo "Plist file not found: $l_plist_file" >&2
    return "$E_PLIST_NO_FILE"
  fi

  [[ "$l_key" != :* ]] && l_key=":$l_key"

  local l_xml
  if ! l_xml=$(Plist::private::buddy -x -c "Print $l_key" "$l_plist_file" 2>&1); then
    if [[ "$l_xml" == *"Does Not Exist"* ]]; then
      return "$E_PLIST_NOT_FOUND"
    fi
    ((!l_quiet)) && printf '%s\n' "$l_xml" >&2
    return "$E_PLIST_CMD_ERR"
  fi

  local l_line l_trimmed l_root_tag=""
  local l_keys=()

  while IFS= read -r l_line; do
    l_trimmed="${l_line#"${l_line%%[![:space:]]*}"}"
    if [[ -z "$l_root_tag" ]]; then
      if [[ "$l_trimmed" =~ ^\<(string|integer|real|true|false|date|data|dict|array)([[:space:]/\>]|$) ]]; then
        l_root_tag="${BASH_REMATCH[1]}"
        if [[ "$l_root_tag" != "dict" ]]; then
          ((!l_quiet)) && echo "Key '$l_key' is of type '$l_root_tag', expected 'dict'" >&2
          return "$E_PLIST_TYPE_MISMATCH"
        fi
      fi
      continue
    fi

    # Immediate child keys of the target <dict> are indented by a single tab in PlistBuddy -x
    if [[ "$l_line" =~ ^$'\t'\<key\>(.*)\</key\>$ ]]; then
      local l_k="${BASH_REMATCH[1]}"
      l_k="${l_k//&lt;/<}"
      l_k="${l_k//&gt;/>}"
      l_k="${l_k//&quot;/\"}"
      l_k="${l_k//&apos;/\'}"
      l_k="${l_k//&amp;/&}"
      l_keys+=("$l_k")
    fi
  done <<< "$l_xml"

  if [[ -n "$l_array_var" ]]; then
    _o_array=("${l_keys[@]}")
  elif ((${#l_keys[@]} > 0)); then
    printf '%s\n' "${l_keys[@]}"
  fi

  return 0
}
