# @file Application.sh
# @brief macOS application discovery, process lifecycle management, and GUI modal helpers.
# @description Provides functions (Application::*) to locate macOS .app bundles via Spotlight or direct path,
#   query running state via LaunchServices, gracefully quit or force-terminate applications,
#   detect and reveal open modal dialogs via System Events, and manage macOS CrashReporter
#   dialogs and Accessibility permission prompts.
# shellcheck shell=bash

[[ -n "${__APPLICATION_SOURCED:-}" ]] && return 0
readonly __APPLICATION_SOURCED=1

[[ -n "${VERBOSE:-}" ]] && echo "Loading ${BASH_SOURCE[0]} from ${BASH_SOURCE[1]:-main}:${BASH_LINENO[0]:-0}"

if [[ "$OSTYPE" != "darwin"* ]]; then
  [[ -n "${VERBOSE:-}" ]] && echo "Skipped loading; did not detect Darwin"
  return 0
fi

# ------------------------------------------------------------------------------
# Dependencies
# ------------------------------------------------------------------------------

source "$(dirname "${BASH_SOURCE[0]}")/Plist.sh"
source "$(dirname "${BASH_SOURCE[0]}")/../Arguments.sh"

# ------------------------------------------------------------------------------
# Exit Status Constants
# ------------------------------------------------------------------------------

readonly E_APP_NOT_FOUND=1     # Application not found, not running, or has no open modal
readonly E_APP_USAGE=3         # Unknown option, missing argument, or invalid variable name
readonly E_APP_NO_BUNDLE_ID=4  # Application bundle lacks a CFBundleIdentifier
readonly E_APP_ACCESSIBILITY=5 # macOS Accessibility permission not granted or timed out
readonly E_APP_FORCE_KILLED=6  # Application hung without a modal and required SIGKILL
readonly E_APP_CMD_ERR=8       # Underlying macOS command (osascript, lsappinfo, kill) failed

# ------------------------------------------------------------------------------
# Internal State
# ------------------------------------------------------------------------------

_PROC_ACCESSIBILITY_VERIFIED=0
_PROC_CRASH_REPORTER_SUPPRESSED=0
_PROC_ORIG_CRASH_DIALOG=""

# ------------------------------------------------------------------------------
# Private Functions
# ------------------------------------------------------------------------------

# @description Validates that a string is a safe Bash variable identifier for nameref binding
#   and does not collide with internal local variable prefixes (_o_ or l_).
Application::private::valid_var_name() {
  local l_name="$1"
  [[ "$l_name" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]] || return 1
  [[ "$l_name" != _o_* && "$l_name" != l_* ]] || return 1
  return 0
}

# @description Restores the macOS CrashReporter DialogType preference to its original value.
#   Registered automatically via add_exit_hook when CrashReporter dialogs are suppressed.
#
# @exitcode 0 CrashReporter preference restored (or was not modified).
Application::private::cleanup_crash_reporter() {
  ((!_PROC_CRASH_REPORTER_SUPPRESSED)) && return 0

  if [[ -n "$_PROC_ORIG_CRASH_DIALOG" ]]; then
    defaults write com.apple.CrashReporter DialogType "$_PROC_ORIG_CRASH_DIALOG"
  else
    defaults delete com.apple.CrashReporter DialogType 2> /dev/null || true
  fi
  _PROC_CRASH_REPORTER_SUPPRESSED=0
}

# @description Suppresses macOS CrashReporter pop-up dialogs prior to force-killing an application
#   and registers an exit hook to restore the previous setting when the script exits.
#
# @exitcode 0 CrashReporter dialogs suppressed.
Application::private::suppress_crash_reporter() {
  ((_PROC_CRASH_REPORTER_SUPPRESSED)) && return 0

  _PROC_ORIG_CRASH_DIALOG=$(defaults read com.apple.CrashReporter DialogType 2> /dev/null || echo "")
  defaults write com.apple.CrashReporter DialogType none
  _PROC_CRASH_REPORTER_SUPPRESSED=1

  if declare -F add_exit_hook > /dev/null; then
    add_exit_hook Application::private::cleanup_crash_reporter
  fi
}

# ------------------------------------------------------------------------------
# Public Functions
# ------------------------------------------------------------------------------

# @description Verifies that the current terminal or runner has macOS Accessibility permissions.
#   If not trusted, triggers the System Settings prompt, displays a macOS alert dialog (in GUI
#   sessions), prints instructions to stderr, and polls until granted or the timeout expires.
#
# @option -t | --timeout Maximum seconds to wait for permission (0 = wait indefinitely; default: 0).
#
# @arg $1 int Optional positional timeout in seconds if -t/--timeout is not used (default: 0).
#
# @stderr Status prompts and timeout error messages.
#
# @exitcode 0 Accessibility permission is granted.
# @exitcode 3 ($E_APP_USAGE) Invalid option or non-integer timeout argument.
# @exitcode 5 ($E_APP_ACCESSIBILITY) Timed out waiting for Accessibility permission.
#
# @example
#   Application::ensure_accessibility
#   Application::ensure_accessibility -t 30
Application::ensure_accessibility() {
  ((_PROC_ACCESSIBILITY_VERIFIED)) && return 0

  local l_timeout=0
  local l_norm_args=()

  Arguments::normalize l_norm_args "$@"
  set -- "${l_norm_args[@]}"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -t | --timeout)
        Arguments::get_value -v l_timeout -- "$1" "${2-}" || return "$E_APP_USAGE"
        if [[ ! "$l_timeout" =~ ^[0-9]+$ ]]; then
          echo "Option $1 requires a non-negative integer timeout in seconds." >&2
          return "$E_APP_USAGE"
        fi
        shift 2
        ;;
      --)
        shift
        break
        ;;
      -*)
        echo "Unknown option: $1" >&2
        return "$E_APP_USAGE"
        ;;
      *)
        if [[ "$1" =~ ^[0-9]+$ ]]; then
          l_timeout="$1"
          shift
        else
          echo "Invalid timeout value: $1" >&2
          return "$E_APP_USAGE"
        fi
        ;;
    esac
  done

  local l_is_trusted
  l_is_trusted=$(osascript -l JavaScript -e '
		ObjC.import("ApplicationServices");
		$.AXIsProcessTrustedWithOptions({kAXTrustedCheckOptionPrompt: true});
	' 2> /dev/null)

  if [[ "$l_is_trusted" == "true" ]]; then
    _PROC_ACCESSIBILITY_VERIFIED=1
    return 0
  fi

  local l_msg="Accessibility permission required. Please grant access in System Settings > Privacy & Security > Accessibility."
  echo "$l_msg" >&2

  if [[ -t 1 || -n "${TERM_PROGRAM:-}" ]]; then
    osascript -e "display alert \"Accessibility Permission Required\" message \"$l_msg\" as warning buttons {\"OK\"} default button \"OK\"" > /dev/null 2>&1 &
  fi

  local l_waited=0
  while [[ "$l_is_trusted" != "true" ]]; do
    if ((l_timeout > 0 && l_waited >= l_timeout)); then
      echo "Timed out after ${l_timeout}s waiting for Accessibility permission." >&2
      return "$E_APP_ACCESSIBILITY"
    fi
    sleep 2
    ((l_waited += 2))
    l_is_trusted=$(osascript -l JavaScript -e '
			ObjC.import("ApplicationServices");
			$.AXIsProcessTrusted();
		' 2> /dev/null)
  done

  echo "Accessibility permission granted!" >&2
  _PROC_ACCESSIBILITY_VERIFIED=1
  return 0
}

# @description Checks whether a macOS application is currently running via LaunchServices.
#
# @arg $1 string Application bundle identifier (e.g., "com.apple.Safari").
#
# @exitcode 0 Application is running.
# @exitcode 1 ($E_APP_NOT_FOUND) Application is not running.
# @exitcode 3 ($E_APP_USAGE) Bundle ID argument is empty.
#
# @example
#   if Application::is_app_running "com.apple.Safari"; then
#     echo "Safari is running"
#   fi
Application::is_app_running() {
  local l_bundle_id="${1-}"
  if [[ -z "$l_bundle_id" ]]; then
    return "$E_APP_USAGE"
  fi
  if [[ -n "$(lsappinfo find bundleid="$l_bundle_id" 2> /dev/null)" ]]; then
    return 0
  fi
  return "$E_APP_NOT_FOUND"
}

# @description Sends a non-blocking AppleScript quit event to an application by bundle ID.
#
# @arg $1 string Application bundle identifier (e.g., "com.apple.Safari").
#
# @exitcode 0 Quit event dispatched in background.
# @exitcode 3 ($E_APP_USAGE) Bundle ID argument is empty.
#
# @example
#   Application::send_gentle_quit "com.apple.Safari"
Application::send_gentle_quit() {
  local l_bundle_id="${1-}"
  if [[ -z "$l_bundle_id" ]]; then
    return "$E_APP_USAGE"
  fi
  osascript -e "tell application id \"$l_bundle_id\" to quit" > /dev/null 2>&1 &
  return 0
}

# @description Suppresses CrashReporter dialogs and forcefully terminates (SIGKILL) an application
#   matching the specified bundle ID.
#
# @arg $1 string Application bundle identifier (e.g., "com.apple.Safari").
#
# @exitcode 0 Signal sent (or no running PID found).
# @exitcode 3 ($E_APP_USAGE) Bundle ID argument is empty.
# @exitcode 8 ($E_APP_CMD_ERR) kill command failed.
#
# @example
#   Application::force_kill_app "com.apple.Safari"
Application::force_kill_app() {
  local l_bundle_id="${1-}"
  if [[ -z "$l_bundle_id" ]]; then
    return "$E_APP_USAGE"
  fi

  local l_pid
  l_pid=$(lsappinfo info -only pid -app "$l_bundle_id" 2> /dev/null | grep -oE '[0-9]+')
  if [[ -n "$l_pid" ]]; then
    Application::private::suppress_crash_reporter
    if ! kill -9 "$l_pid" 2> /dev/null; then
      return "$E_APP_CMD_ERR"
    fi
  fi
  return 0
}

# @description Checks whether a running application currently has open windows or modal sheets
#   via System Events. Automatically verifies Accessibility permissions first.
#
# @arg $1 string Application bundle identifier (e.g., "com.apple.Safari").
#
# @exitcode 0 Application has one or more open windows or sheets.
# @exitcode 1 ($E_APP_NOT_FOUND) Application has no open windows/sheets or is not running.
# @exitcode 3 ($E_APP_USAGE) Bundle ID argument is empty.
# @exitcode 5 ($E_APP_ACCESSIBILITY) Accessibility permission check failed or timed out.
# @exitcode 8 ($E_APP_CMD_ERR) osascript returned unexpected output.
#
# @example
#   if Application::has_open_modal "com.apple.TextEdit"; then
#     echo "Save dialog or window is open"
#   fi
Application::has_open_modal() {
  local l_bundle_id="${1-}"
  if [[ -z "$l_bundle_id" ]]; then
    return "$E_APP_USAGE"
  fi

  local l_acc_rc=0
  Application::ensure_accessibility || l_acc_rc=$?
  ((l_acc_rc != 0)) && return "$l_acc_rc"

  local l_win_count
  l_win_count=$(osascript -e "
		tell application \"System Events\"
			set matchedProcs to (every process whose bundle identifier is \"$l_bundle_id\")
			if (count of matchedProcs) > 0 then
				tell item 1 of matchedProcs
					return (count of windows) + (count of sheets of windows)
				end tell
			end if
			return 0
		end tell
	" 2> /dev/null)

  if [[ ! "$l_win_count" =~ ^[0-9]+$ ]]; then
    return "$E_APP_CMD_ERR"
  fi
  ((l_win_count > 0)) && return 0
  return "$E_APP_NOT_FOUND"
}

# @description Unhides a running application and brings its windows/modals to the foreground
#   via System Events. Automatically verifies Accessibility permissions first.
#
# @arg $1 string Application bundle identifier (e.g., "com.apple.TextEdit").
#
# @exitcode 0 Application revealed and brought to front.
# @exitcode 3 ($E_APP_USAGE) Bundle ID argument is empty.
# @exitcode 5 ($E_APP_ACCESSIBILITY) Accessibility permission check failed or timed out.
# @exitcode 8 ($E_APP_CMD_ERR) osascript execution failed.
#
# @example
#   Application::reveal_app "com.apple.TextEdit"
Application::reveal_app() {
  local l_bundle_id="${1-}"
  if [[ -z "$l_bundle_id" ]]; then
    return "$E_APP_USAGE"
  fi

  local l_acc_rc=0
  Application::ensure_accessibility || l_acc_rc=$?
  ((l_acc_rc != 0)) && return "$l_acc_rc"

  if ! osascript -e "
		tell application \"System Events\"
			set matchedProcs to (every process whose bundle identifier is \"$l_bundle_id\")
			if (count of matchedProcs) > 0 then
				tell item 1 of matchedProcs
					set visible to true
					set frontmost to true
				end tell
			end if
		end tell
	" > /dev/null 2>&1; then
    return "$E_APP_CMD_ERR"
  fi
  return 0
}

# @description Locates a macOS application bundle by direct path, bundle ID, or display/bundle name
#   and populates caller-provided variables via nameref options.
#
# @option -e | --exact Require an exact match on bundle ID, CFBundleDisplayName, CFBundleName, or .app name.
# @option --no-helpers Ignore nested helper bundles inside another .app (e.g., LoginItems or Frameworks).
# @option -p | --path <var> Store the resolved .app bundle path in <var>.
# @option -i | --id | --bundle-id <var> Store CFBundleIdentifier in <var>.
# @option -n | --name | --display-name <var> Store the localized or bundle display name in <var>.
# @option -v | --version <var> Store CFBundleShortVersionString / CFBundleVersion in <var>.
#
# @arg $1 string Application name, bundle ID, or direct path to a .app bundle.
#
# @stderr Error message if the target argument is empty, an unknown option is provided, or a variable name is invalid.
#
# @exitcode 0 Matching application found and requested output variables populated.
# @exitcode 1 ($E_APP_NOT_FOUND) No matching application found.
# @exitcode 3 ($E_APP_USAGE) Unknown option, missing target argument, or invalid nameref variable name.
#
# @example
#   local app_path display_name
#   Application::get_app_info -p app_path -n display_name "Safari"
Application::get_app_info() {
  local l_strict_exact=0
  local l_no_helpers=0
  local l_path_var=""
  local l_id_var=""
  local l_name_var=""
  local l_ver_var=""
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- "${l_norm_args[@]}"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -e | --exact)
        l_strict_exact=1
        shift
        ;;
      --no-helpers)
        l_no_helpers=1
        shift
        ;;
      -p | --path)
        Arguments::get_value -v l_path_var -- "$1" "${2-}" || return "$E_APP_USAGE"
        shift 2
        ;;
      -i | --id | --bundle-id)
        Arguments::get_value -v l_id_var -- "$1" "${2-}" || return "$E_APP_USAGE"
        shift 2
        ;;
      -n | --name | --display-name)
        Arguments::get_value -v l_name_var -- "$1" "${2-}" || return "$E_APP_USAGE"
        shift 2
        ;;
      -v | --version)
        Arguments::get_value -v l_ver_var -- "$1" "${2-}" || return "$E_APP_USAGE"
        shift 2
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        echo "Unknown option: $1" >&2
        return "$E_APP_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done

  set -- "${l_positional_args[@]}"

  local l_var_check
  for l_var_check in "$l_path_var" "$l_id_var" "$l_name_var" "$l_ver_var"; do
    if [[ -n "$l_var_check" ]] && ! Application::private::valid_var_name "$l_var_check"; then
      echo "Invalid variable name: $l_var_check" >&2
      return "$E_APP_USAGE"
    fi
  done

  local _o_app_path _o_bundle_id _o_display_name _o_version
  [[ -n "$l_path_var" ]] && local -n _o_app_path="$l_path_var"
  [[ -n "$l_id_var" ]] && local -n _o_bundle_id="$l_id_var"
  [[ -n "$l_name_var" ]] && local -n _o_display_name="$l_name_var"
  [[ -n "$l_ver_var" ]] && local -n _o_version="$l_ver_var"

  local l_target="${1-}"
  l_target="${l_target%/}"
  if [[ -z "$l_target" ]]; then
    echo "Cannot search for empty application. Please provide an application name or bundle ID." >&2
    return "$E_APP_USAGE"
  fi

  local l_app_path="" l_version="" l_plist_file="" l_bundle_id="" l_display_name=""

  # Fast path: Caller passed a direct .app bundle path
  l_plist_file="$l_target/Contents/Info.plist"
  if [[ "$l_target" == *.app && -d "$l_target" && -f "$l_plist_file" ]]; then
    if ((l_no_helpers)) && [[ "$l_target" == *.app/*.app ]]; then
      return "$E_APP_NOT_FOUND"
    fi
    l_app_path="$l_target"
    l_version=$(Plist::get -q "$l_plist_file" CFBundleShortVersionString \
      || Plist::get -q "$l_plist_file" CFBundleVersion || true)
    l_bundle_id=$(Plist::get -q "$l_plist_file" CFBundleIdentifier || true)
    l_display_name=$(Plist::get -q "$l_plist_file" CFBundleDisplayName \
      || Plist::get -q "$l_plist_file" CFBundleName \
      || basename "$l_target" .app)
  fi

  # Spotlight search path: Caller passed a bundle ID or app name
  if [[ -z "$l_app_path" ]]; then
    local l_query_var="$l_target"
    l_query_var="${l_query_var//\\/\\\\}"
    l_query_var="${l_query_var//\'/\\\'}"
    l_query_var="${l_query_var//\*/\\*}"
    local l_query="kMDItemContentType == 'com.apple.application-bundle' && (kMDItemCFBundleIdentifier == '$l_query_var' || kMDItemDisplayName == '*$l_query_var*'c)"

    local l_target_lower="${l_target,,}"
    l_target_lower="${l_target_lower%.app}"

    local l_best_score=0
    local l_cand_app_path l_cand_version l_cand_plist_name l_cand_bundle_id
    local l_cand_dir_name l_cand_disp_name l_cand_bundle_name l_cand_resolved_name
    local l_is_exact l_is_top_level l_tier l_score

    while IFS= read -r l_cand_app_path; do
      [[ ! -d "$l_cand_app_path" ]] && continue
      l_cand_plist_name="$l_cand_app_path/Contents/Info.plist"
      [[ ! -f "$l_cand_plist_name" ]] && continue

      # Exclude unwanted locations early
      if [[ "$l_cand_app_path" =~ ^/Volumes/.*\.app$ ]] \
        || [[ "$l_cand_app_path" =~ ^/Users/[^/]+/Downloads/.*\.app$ ]] \
        || [[ "$l_cand_app_path" =~ ^/Users/[^/]+/Library/Developer/.*\.app$ ]]; then
        continue
      fi

      # Check top-level vs. nested helper bundle
      l_is_top_level=1
      [[ "$l_cand_app_path" == *.app/*.app ]] && l_is_top_level=0
      ((l_no_helpers && !l_is_top_level)) && continue

      # Read identifiers and names once for exact-match checking and caching
      l_cand_bundle_id=$(Plist::get -q "$l_cand_plist_name" CFBundleIdentifier || true)
      l_cand_disp_name=$(Plist::get -q "$l_cand_plist_name" CFBundleDisplayName || true)
      l_cand_bundle_name=$(Plist::get -q "$l_cand_plist_name" CFBundleName || true)
      l_cand_dir_name=$(basename "$l_cand_app_path" .app)
      l_cand_resolved_name="${l_cand_disp_name:-${l_cand_bundle_name:-$l_cand_dir_name}}"

      l_is_exact=0
      if [[ "${l_cand_bundle_id,,}" == "$l_target_lower" ||
        "${l_cand_disp_name,,}" == "$l_target_lower" ||
        "${l_cand_bundle_name,,}" == "$l_target_lower" ||
        "${l_cand_dir_name,,}" == "$l_target_lower" ]]; then
        l_is_exact=1
      fi
      ((l_strict_exact && !l_is_exact)) && continue

      # Read version if present (allowed to be empty for version-less helper bundles)
      l_cand_version=$(Plist::get -q "$l_cand_plist_name" CFBundleShortVersionString \
        || Plist::get -q "$l_cand_plist_name" CFBundleVersion || true)

      # Determine directory tier (3 = System/Applications, 2 = ~/Applications, 1 = Other)
      if [[ "$l_cand_app_path" =~ ^(/System)?/Applications/.*\.app$ ]]; then
        l_tier=3
      elif [[ "$l_cand_app_path" =~ ^/Users/[^/]+/Applications/.*\.app$ ]]; then
        l_tier=2
      else
        l_tier=1
      fi

      # Exact matches (+20) outrank partial matches; top-level (+5) outranks nested helpers
      l_score=$((l_tier + l_is_top_level * 5 + l_is_exact * 20))
      if ((l_score > l_best_score)); then
        l_best_score=$l_score
        l_app_path="$l_cand_app_path"
        l_version="$l_cand_version"
        l_bundle_id="$l_cand_bundle_id"
        l_display_name="$l_cand_resolved_name"
        l_plist_file="$l_cand_plist_name"
        ((l_best_score == 28)) && break
      fi
    done < <(mdfind "$l_query")
  fi

  [[ -z "$l_app_path" ]] && return "$E_APP_NOT_FOUND"

  [[ -n "$l_path_var" ]] && _o_app_path="$l_app_path"
  [[ -n "$l_id_var" ]] && _o_bundle_id="$l_bundle_id"

  if [[ -n "$l_name_var" ]]; then
    local l_localized_name
    l_localized_name=$(mdls -name kMDItemDisplayName -raw "$l_app_path" 2> /dev/null)
    if [[ -n "$l_localized_name" && "$l_localized_name" != "(null)" ]]; then
      _o_display_name="${l_localized_name%.app}"
    else
      _o_display_name="${l_display_name%.app}"
    fi
  fi

  [[ -n "$l_ver_var" ]] && _o_version="$l_version"

  return 0
}

# @description Gracefully quits a running macOS application and waits for it to close.
#   Retries gentle quit events until --quit-timeout is reached; if an open modal dialog blocks exit,
#   reveals the application and reminds the user at --modal-remind-interval. Force-kills the app if
#   it remains hung with no visible modal.
#
# @option --quit-timeout Seconds to retry gentle quit before checking modals or force-killing (default: 9).
# @option --quit-retry-interval Seconds between gentle quit retries during quit timeout (default: 1.5).
# @option --modal-remind-interval Seconds between console reminders while waiting on a modal (default: 30).
#
# @arg $1 string Application name, bundle ID, or direct path to a .app bundle.
#
# @stdout Status messages when a blocking modal is detected, reminders are printed, or force-kill occurs.
# @stderr Error message if an unknown option is supplied or the application cannot be resolved.
#
# @exitcode 0 Application was not running or closed cleanly.
# @exitcode 1 ($E_APP_NOT_FOUND) Application could not be found.
# @exitcode 3 ($E_APP_USAGE) Unknown option or missing application argument.
# @exitcode 4 ($E_APP_NO_BUNDLE_ID) Application bundle has no CFBundleIdentifier.
# @exitcode 5 ($E_APP_ACCESSIBILITY) Accessibility permission check failed while inspecting modals.
# @exitcode 6 ($E_APP_FORCE_KILLED) Application hung without a modal and required SIGKILL.
# @exitcode 8 ($E_APP_CMD_ERR) Failed to force-kill hung application.
#
# @example
#   Application::wait_for_app_to_close --quit-timeout 15 "Safari"
Application::wait_for_app_to_close() {
  local l_quit_timeout=9           # Seconds to retry gentle quit before checking modals / killing
  local l_quit_retry_interval=1.5  # Seconds between gentle quit retries during QUIT_TIMEOUT
  local l_modal_remind_interval=30 # Seconds between reminder messages while waiting on a modal
  local l_norm_args=()
  local l_positional_args=()

  Arguments::normalize l_norm_args "$@"
  set -- "${l_norm_args[@]}"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --quit-timeout)
        Arguments::get_value -v l_quit_timeout -- "$1" "${2-}" || return "$E_APP_USAGE"
        shift 2
        ;;
      --quit-retry-interval)
        Arguments::get_value -v l_quit_retry_interval -- "$1" "${2-}" || return "$E_APP_USAGE"
        shift 2
        ;;
      --modal-remind-interval)
        Arguments::get_value -v l_modal_remind_interval -- "$1" "${2-}" || return "$E_APP_USAGE"
        shift 2
        ;;
      --)
        shift
        l_positional_args+=("$@")
        break
        ;;
      -*)
        echo "Unknown option: $1" >&2
        return "$E_APP_USAGE"
        ;;
      *)
        l_positional_args+=("$1")
        shift
        ;;
    esac
  done
  set -- "${l_positional_args[@]}"

  local l_target="${1-}"
  if [[ -z "$l_target" ]]; then
    echo "Application name or path is missing." >&2
    return "$E_APP_USAGE"
  fi

  local out_app_path=""
  local out_bundle_id=""
  local out_display_name=""
  local l_info_rc=0
  Application::get_app_info -p out_app_path -i out_bundle_id -n out_display_name "$l_target" || l_info_rc=$?
  if ((l_info_rc != 0)); then
    return "$l_info_rc"
  fi
  if [[ -z "$out_bundle_id" ]]; then
    echo "Skipping (no Bundle ID found): $out_app_path" >&2
    return "$E_APP_NO_BUNDLE_ID"
  fi

  local l_max_ticks l_retry_ticks l_remind_ticks
  l_max_ticks=$(awk "BEGIN {print int($l_quit_timeout * 2)}")
  l_retry_ticks=$(awk "BEGIN {print int($l_quit_retry_interval * 2)}")
  l_remind_ticks=$(awk "BEGIN {print int($l_modal_remind_interval * 2)}")

  local l_elapsed=0
  local l_modal_revealed=0
  local l_modal_wait_ticks=0
  local l_force_killed=0

  if ! Application::is_app_running "$out_bundle_id"; then
    return 0
  fi

  while Application::is_app_running "$out_bundle_id"; do
    if ((l_elapsed < l_max_ticks)); then
      if ((l_elapsed == 0 || (l_retry_ticks > 0 && l_elapsed % l_retry_ticks == 0))); then
        Application::send_gentle_quit "$out_bundle_id"
      fi
    else
      local l_modal_rc=0
      Application::has_open_modal "$out_bundle_id" || l_modal_rc=$?
      if ((l_modal_rc == 0)); then
        if ((l_modal_revealed == 0)); then
          echo "[MODAL DETECTED] Waiting for user to close $out_display_name..."
          Application::reveal_app "$out_bundle_id"
          l_modal_revealed=1
          l_modal_wait_ticks=0
        elif ((l_modal_wait_ticks > 0 && l_modal_wait_ticks % l_remind_ticks == 0)); then
          local l_waited_sec=$((l_modal_wait_ticks / 2))
          echo "[WAITING] Still waiting for user to close $out_display_name (${l_waited_sec}s elapsed)..."
        fi
        ((l_modal_wait_ticks++))
      elif ((l_modal_rc != E_APP_NOT_FOUND)); then
        return "$l_modal_rc"
      else
        if ((l_modal_revealed == 1)); then
          Application::send_gentle_quit "$out_bundle_id"
          sleep 1
          Application::is_app_running "$out_bundle_id" || break
        fi
        echo "[FORCE KILL] $out_display_name hung with no visible modal"
        l_force_killed=1
        Application::force_kill_app "$out_bundle_id" || return $?
        break
      fi
    fi
    sleep 0.5
    ((l_elapsed++))
  done

  ((l_force_killed)) && return "$E_APP_FORCE_KILLED"
  return 0
}
