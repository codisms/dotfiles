#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031,SC2329

bats_require_minimum_version 1.5.0

# Helper to build realistic .app bundles with real Info.plist files
make_mock_app() {
  local base_dir="$1" rel_path="$2" bundle_id="$3" disp_name="$4" version="$5"
  local app_dir="$base_dir/$rel_path"
  local plist="$app_dir/Contents/Info.plist"
  mkdir -p "$app_dir/Contents"

  /usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string '$bundle_id'" "$plist" > /dev/null
  [[ -n "$disp_name" ]] && /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string '$disp_name'" "$plist" > /dev/null
  [[ -n "$version" ]] && /usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string '$version'" "$plist" > /dev/null
  return 0
}

setup_file() {
  touch "${BATS_RUN_TMPDIR}/.metadata_never_index"
}

setup() {
  source "${BATS_TEST_DIRNAME}/Application.sh"

  # Build mock fixture tree inside BATS's per-test temp directory
  make_mock_app "$BATS_TEST_TMPDIR" "Applications/GoodNotes.app" "com.goodnotes.app" "GoodNotes" "6.1.0"
  make_mock_app "$BATS_TEST_TMPDIR" "Applications/Notes.app" "com.apple.Notes" "Notes" "4.11"
  make_mock_app "$BATS_TEST_TMPDIR" "Applications/Foo.app" "com.example.Foo" "Foo" "2.0"
  make_mock_app "$BATS_TEST_TMPDIR" "Applications/Foo.app/Contents/Library/LoginItems/FooHelper.app" "com.example.FooHelper" "FooHelper" ""
  make_mock_app "$BATS_TEST_TMPDIR" "Applications/NoBundleId.app" "" "NoBundleId" "1.0"

  EXCLUDED_TEST_PATHS=()

  CALL_LOG="$BATS_TEST_TMPDIR/calls.log"
  : > "$CALL_LOG"

  # Default mock state
  MOCK_MDFIND_RESULTS=()
  MOCK_MDLS_NAME=""
  MOCK_APP_RUNNING=0
  MOCK_APP_PID="12345"
  MOCK_ACCESSIBILITY_TRUSTED="true"
  MOCK_MODAL_COUNT=0
  MOCK_ORIG_CRASH_DIALOG="CrashReport"
  MOCK_QUIT_AFTER_TICKS=0
  MOCK_SLEEP_TICKS=0
  EXIT_HOOKS_REGISTERED=()

  add_exit_hook() {
    EXIT_HOOKS_REGISTERED+=("$1")
  }

  mdfind() {
    printf '%s\n' "${MOCK_MDFIND_RESULTS[@]}"
  }

  mdls() {
    if [[ -n "$MOCK_MDLS_NAME" ]]; then
      printf '%s' "$MOCK_MDLS_NAME"
    else
      printf '(null)'
    fi
  }

  sleep() {
    ((MOCK_SLEEP_TICKS++)) || true
    if ((MOCK_QUIT_AFTER_TICKS > 0 && MOCK_SLEEP_TICKS >= MOCK_QUIT_AFTER_TICKS)); then
      MOCK_APP_RUNNING=0
    fi
  }

  lsappinfo() {
    printf 'lsappinfo %s\n' "$*" >> "$CALL_LOG"
    case "$1" in
      find)
        ((MOCK_APP_RUNNING)) && printf 'ASN:0x0-0x12345:\n'
        ;;
      info)
        ((MOCK_APP_RUNNING)) && printf '"pid"=%s\n' "$MOCK_APP_PID"
        ;;
    esac
  }

  osascript() {
    printf 'osascript %s\n' "$*" >> "$CALL_LOG"
    if [[ "$*" == *"AXIsProcessTrusted"* ]]; then
      printf '%s\n' "$MOCK_ACCESSIBILITY_TRUSTED"
    elif [[ "$*" == *"count of windows"* ]]; then
      printf '%s\n' "$MOCK_MODAL_COUNT"
    elif [[ "$*" == *"to quit"* ]]; then
      printf 'GENTLE_QUIT\n' >> "$CALL_LOG"
    elif [[ "$*" == *"set frontmost to true"* ]]; then
      printf 'REVEAL_APP\n' >> "$CALL_LOG"
    fi
  }

  kill() {
    printf 'kill %s\n' "$*" >> "$CALL_LOG"
    MOCK_APP_RUNNING=0
  }

  defaults() {
    printf 'defaults %s\n' "$*" >> "$CALL_LOG"
    if [[ "$1" == "read" && "$3" == "DialogType" ]]; then
      if [[ -n "$MOCK_ORIG_CRASH_DIALOG" ]]; then
        printf '%s\n' "$MOCK_ORIG_CRASH_DIALOG"
      else
        return 1
      fi
    fi
  }
}

teardown() {
  local p
  for p in "${EXCLUDED_TEST_PATHS[@]}"; do
    [[ -d "$p" ]] && rm -rf "$p"
  done
  rm -rf "${BATS_TEST_TMPDIR:?}/"* 2> /dev/null || true
}

# --- Application::get_app_info ---

@test "Application::get_app_info: exact match beats partial match even when partial appears first" {
  MOCK_MDFIND_RESULTS=(
    "$BATS_TEST_TMPDIR/Applications/GoodNotes.app"
    "$BATS_TEST_TMPDIR/Applications/Notes.app"
  )

  local p id name ver
  Application::get_app_info -p p -i id -n name -v ver "Notes"
  [ "$p" = "$BATS_TEST_TMPDIR/Applications/Notes.app" ]
  [ "$id" = "com.apple.Notes" ]
  [ "$name" = "Notes" ]
  [ "$ver" = "4.11" ]
}

@test "Application::get_app_info: supports long options and options after target" {
  MOCK_MDFIND_RESULTS=(
    "$BATS_TEST_TMPDIR/Applications/Notes.app"
  )

  local p="" id="" name="" ver=""
  Application::get_app_info "Notes" --path=p --bundle-id id --name=name --version ver
  [ "$p" = "$BATS_TEST_TMPDIR/Applications/Notes.app" ]
  [ "$id" = "com.apple.Notes" ]
  [ "$name" = "Notes" ]
  [ "$ver" = "4.11" ]
}

@test "Application::get_app_info: returns E_APP_USAGE on missing target, bad flags, or invalid var names" {
  run Application::get_app_info
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::get_app_info --unknown-flag "Notes"
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::get_app_info -p
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::get_app_info -p "123_invalid" "Notes"
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::get_app_info -i "l_reserved" "Notes"
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::get_app_info -n "_o_reserved" "Notes"
  [ "$status" -eq "$E_APP_USAGE" ]
}

@test "Application::get_app_info: top-level app beats nested helper on partial match" {
  MOCK_MDFIND_RESULTS=(
    "$BATS_TEST_TMPDIR/Applications/Foo.app/Contents/Library/LoginItems/FooHelper.app"
    "$BATS_TEST_TMPDIR/Applications/Foo.app"
  )

  local p
  Application::get_app_info -p p "Foo"
  [ "$p" = "$BATS_TEST_TMPDIR/Applications/Foo.app" ]
}

@test "Application::get_app_info: exact match selects version-less nested helper bundle" {
  MOCK_MDFIND_RESULTS=(
    "$BATS_TEST_TMPDIR/Applications/Foo.app/Contents/Library/LoginItems/FooHelper.app"
    "$BATS_TEST_TMPDIR/Applications/Foo.app"
  )

  local p ver="sentinel"
  Application::get_app_info -p p -v ver "FooHelper"
  [ "$p" = "$BATS_TEST_TMPDIR/Applications/Foo.app/Contents/Library/LoginItems/FooHelper.app" ]
  [ -z "$ver" ]
}

@test "Application::get_app_info: --no-helpers rejects exact nested helper match with E_APP_NOT_FOUND" {
  MOCK_MDFIND_RESULTS=(
    "$BATS_TEST_TMPDIR/Applications/Foo.app/Contents/Library/LoginItems/FooHelper.app"
  )

  run Application::get_app_info --no-helpers "FooHelper"
  [ "$status" -eq "$E_APP_NOT_FOUND" ]
}

@test "Application::get_app_info: --exact rejects partial matches with E_APP_NOT_FOUND" {
  MOCK_MDFIND_RESULTS=(
    "$BATS_TEST_TMPDIR/Applications/GoodNotes.app"
  )

  run Application::get_app_info --exact "GoodNote"
  [ "$status" -eq "$E_APP_NOT_FOUND" ]
}

@test "Application::get_app_info: excludes apps inside ~/Downloads and ~/Library/Developer" {
  local uid="bats_excluded_$$_${RANDOM}"
  local dl_app="$HOME/Downloads/${uid}.app"
  local dev_app="$HOME/Library/Developer/${uid}.app"

  EXCLUDED_TEST_PATHS+=("$dl_app" "$dev_app")
  make_mock_app "$HOME/Downloads" "${uid}.app" "com.test.${uid}" "ExcludedTestApp" "1.0"
  make_mock_app "$HOME/Library/Developer" "${uid}.app" "com.test.${uid}" "ExcludedTestApp" "1.0"

  MOCK_MDFIND_RESULTS=(
    "$dl_app"
    "$dev_app"
  )

  run Application::get_app_info "ExcludedTestApp"
  [ "$status" -eq "$E_APP_NOT_FOUND" ]
}

@test "Application::get_app_info: direct .app path fast path uses localized mdls name and strips .app" {
  MOCK_MDLS_NAME="Notizen.app"

  local p id name ver
  Application::get_app_info -p p -i id -n name -v ver "$BATS_TEST_TMPDIR/Applications/Notes.app"
  [ "$p" = "$BATS_TEST_TMPDIR/Applications/Notes.app" ]
  [ "$id" = "com.apple.Notes" ]
  [ "$name" = "Notizen" ]
  [ "$ver" = "4.11" ]
}

# --- Application::is_app_running ---

@test "Application::is_app_running returns 0 when running, E_APP_NOT_FOUND when stopped, and E_APP_USAGE when empty" {
  run Application::is_app_running ""
  [ "$status" -eq "$E_APP_USAGE" ]

  MOCK_APP_RUNNING=0
  run Application::is_app_running "com.apple.Safari"
  [ "$status" -eq "$E_APP_NOT_FOUND" ]

  MOCK_APP_RUNNING=1
  run Application::is_app_running "com.apple.Safari"
  [ "$status" -eq 0 ]
}

# --- Application::send_gentle_quit ---

@test "Application::send_gentle_quit dispatches AppleScript quit and returns E_APP_USAGE on empty bundle ID" {
  run Application::send_gentle_quit ""
  [ "$status" -eq "$E_APP_USAGE" ]

  Application::send_gentle_quit "com.apple.Safari"
  wait
  grep -q "GENTLE_QUIT" "$CALL_LOG"
}

# --- Application::force_kill_app & CrashReporter suppression ---

@test "Application::force_kill_app suppresses CrashReporter, kills PID, and restores preference on cleanup" {
  MOCK_APP_RUNNING=1
  MOCK_APP_PID="9876"
  MOCK_ORIG_CRASH_DIALOG="Developer"

  Application::force_kill_app "com.apple.Safari"

  grep -q "defaults write com.apple.CrashReporter DialogType none" "$CALL_LOG"
  grep -q "kill -9 9876" "$CALL_LOG"
  [ "${#EXIT_HOOKS_REGISTERED[@]}" -eq 1 ]
  [ "${EXIT_HOOKS_REGISTERED[0]}" = "Application::private::cleanup_crash_reporter" ]

  Application::private::cleanup_crash_reporter
  grep -q "defaults write com.apple.CrashReporter DialogType Developer" "$CALL_LOG"
}

@test "Application::private::cleanup_crash_reporter deletes DialogType when none existed originally" {
  MOCK_APP_RUNNING=1
  MOCK_ORIG_CRASH_DIALOG=""

  Application::force_kill_app "com.apple.Safari"
  Application::private::cleanup_crash_reporter

  grep -q "defaults delete com.apple.CrashReporter DialogType" "$CALL_LOG"
}

@test "Application::force_kill_app returns E_APP_USAGE when empty and E_APP_CMD_ERR when kill fails" {
  run Application::force_kill_app ""
  [ "$status" -eq "$E_APP_USAGE" ]

  MOCK_APP_RUNNING=1
  kill() { return 1; }

  run Application::force_kill_app "com.apple.Safari"
  [ "$status" -eq "$E_APP_CMD_ERR" ]
}

# --- Application::ensure_accessibility ---

@test "Application::ensure_accessibility caches trusted state after first check" {
  MOCK_ACCESSIBILITY_TRUSTED="true"

  Application::ensure_accessibility
  Application::ensure_accessibility

  local count
  count=$(grep -c "AXIsProcessTrusted" "$CALL_LOG")
  [ "$count" -eq 1 ]
}

@test "Application::ensure_accessibility returns E_APP_ACCESSIBILITY on timeout" {
  MOCK_ACCESSIBILITY_TRUSTED="false"

  run Application::ensure_accessibility -t 4
  [ "$status" -eq "$E_APP_ACCESSIBILITY" ]
  [[ "$output" == *"Timed out after 4s"* ]]
}

@test "Application::ensure_accessibility returns E_APP_USAGE for invalid timeout arguments" {
  run Application::ensure_accessibility -t "abc"
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::ensure_accessibility --unknown-flag
  [ "$status" -eq "$E_APP_USAGE" ]
}

# --- Application::has_open_modal & Application::reveal_app ---

@test "Application::has_open_modal checks window/sheet count and returns distinct E_APP_* codes" {
  run Application::has_open_modal ""
  [ "$status" -eq "$E_APP_USAGE" ]

  MOCK_MODAL_COUNT=0
  run Application::has_open_modal "com.apple.TextEdit"
  [ "$status" -eq "$E_APP_NOT_FOUND" ]

  MOCK_MODAL_COUNT=2
  run Application::has_open_modal "com.apple.TextEdit"
  [ "$status" -eq 0 ]

  _PROC_ACCESSIBILITY_VERIFIED=0
  MOCK_ACCESSIBILITY_TRUSTED="false"
  run Application::ensure_accessibility -t 2
  [ "$status" -eq "$E_APP_ACCESSIBILITY" ]
}

@test "Application::reveal_app brings application to front or returns E_APP_USAGE when empty" {
  run Application::reveal_app ""
  [ "$status" -eq "$E_APP_USAGE" ]

  Application::reveal_app "com.apple.TextEdit"
  grep -q "REVEAL_APP" "$CALL_LOG"
}

# --- Application::wait_for_app_to_close ---

@test "Application::wait_for_app_to_close returns E_APP_USAGE, E_APP_NOT_FOUND, and E_APP_NO_BUNDLE_ID appropriately" {
  run Application::wait_for_app_to_close
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::wait_for_app_to_close --unknown-flag "Safari"
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::wait_for_app_to_close "NonExistentAppXYZ"
  [ "$status" -eq "$E_APP_NOT_FOUND" ]

  run Application::wait_for_app_to_close "$BATS_TEST_TMPDIR/Applications/NoBundleId.app"
  [ "$status" -eq "$E_APP_NO_BUNDLE_ID" ]
}

@test "Application::wait_for_app_to_close returns 0 immediately if app is not running" {
  MOCK_APP_RUNNING=0

  run Application::wait_for_app_to_close "$BATS_TEST_TMPDIR/Applications/Notes.app"
  [ "$status" -eq 0 ]
}

@test "Application::wait_for_app_to_close sends gentle quit and returns 0 when app closes cleanly" {
  MOCK_APP_RUNNING=1
  MOCK_QUIT_AFTER_TICKS=2

  run Application::wait_for_app_to_close --quit-timeout 5 "$BATS_TEST_TMPDIR/Applications/Notes.app"
  [ "$status" -eq 0 ]
  grep -q "GENTLE_QUIT" "$CALL_LOG"
  run ! grep -q "kill -9" "$CALL_LOG"
}

@test "Application::wait_for_app_to_close reveals modal and reminds user before closing" {
  MOCK_APP_RUNNING=1
  MOCK_MODAL_COUNT=1
  MOCK_QUIT_AFTER_TICKS=9

  run Application::wait_for_app_to_close --quit-timeout 2 --modal-remind-interval 2 "$BATS_TEST_TMPDIR/Applications/Notes.app"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[MODAL DETECTED]"* ]]
  [[ "$output" == *"[WAITING]"* ]]
  grep -q "REVEAL_APP" "$CALL_LOG"
}

@test "Application::wait_for_app_to_close force-kills hung app with no modal and returns E_APP_FORCE_KILLED" {
  MOCK_APP_RUNNING=1
  MOCK_MODAL_COUNT=0
  MOCK_APP_PID="5544"

  run Application::wait_for_app_to_close --quit-timeout 2 "$BATS_TEST_TMPDIR/Applications/Notes.app"
  [ "$status" -eq "$E_APP_FORCE_KILLED" ]
  [[ "$output" == *"[FORCE KILL]"* ]]
  grep -q "kill -9 5544" "$CALL_LOG"
}
# --- Additional Application::get_app_info tests ---

@test "Application::get_app_info: supports combined short flags via Arguments::normalize" {
  MOCK_MDFIND_RESULTS=(
    "$BATS_TEST_TMPDIR/Applications/GoodNotes.app"
    "$BATS_TEST_TMPDIR/Applications/Notes.app"
  )

  local p=""
  Application::get_app_info -ep p "Notes"
  [ "$p" = "$BATS_TEST_TMPDIR/Applications/Notes.app" ]
}

# --- Additional Application::ensure_accessibility tests ---

@test "Application::ensure_accessibility supports --timeout=N syntax" {
  MOCK_ACCESSIBILITY_TRUSTED="false"

  run Application::ensure_accessibility --timeout=2
  [ "$status" -eq "$E_APP_ACCESSIBILITY" ]
  [[ "$output" == *"Timed out after 2s"* ]]
}

# --- Additional Application::has_open_modal & Application::reveal_app tests ---

@test "Application::has_open_modal returns E_APP_CMD_ERR when osascript returns non-numeric output" {
  osascript() {
    if [[ "$*" == *"AXIsProcessTrusted"* ]]; then
      printf 'true\n'
    else
      printf 'invalid_output\n'
    fi
  }

  run Application::has_open_modal "com.apple.TextEdit"
  [ "$status" -eq "$E_APP_CMD_ERR" ]
}

@test "Application::reveal_app returns E_APP_ACCESSIBILITY when untrusted and E_APP_CMD_ERR on osascript failure" {
  _PROC_ACCESSIBILITY_VERIFIED=0
  MOCK_ACCESSIBILITY_TRUSTED="false"
  Application::ensure_accessibility() { return "$E_APP_ACCESSIBILITY"; }

  run Application::reveal_app "com.apple.TextEdit"
  [ "$status" -eq "$E_APP_ACCESSIBILITY" ]

  Application::ensure_accessibility() { return 0; }
  osascript() { return 1; }

  run Application::reveal_app "com.apple.TextEdit"
  [ "$status" -eq "$E_APP_CMD_ERR" ]
}

# --- Additional Application::wait_for_app_to_close tests ---

@test "Application::wait_for_app_to_close returns E_APP_USAGE when option values are missing or collide with next flag" {
  run Application::wait_for_app_to_close --quit-timeout
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::wait_for_app_to_close --quit-timeout --quit-retry-interval 1 "$BATS_TEST_TMPDIR/Applications/Notes.app"
  [ "$status" -eq "$E_APP_USAGE" ]

  run Application::wait_for_app_to_close --modal-remind-interval=
  [ "$status" -eq "$E_APP_USAGE" ]
}

@test "Application::wait_for_app_to_close supports --option=value syntax via Arguments::normalize" {
  MOCK_APP_RUNNING=1
  MOCK_QUIT_AFTER_TICKS=2

  run Application::wait_for_app_to_close --quit-timeout=5 --quit-retry-interval=1 "$BATS_TEST_TMPDIR/Applications/Notes.app"
  [ "$status" -eq 0 ]
  grep -q "GENTLE_QUIT" "$CALL_LOG"
}
