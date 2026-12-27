#!/usr/bin/env bats
# shellcheck disable=SC2016

bats_require_minimum_version 1.5.0

setup() {
  INIT_SCRIPT="${BATS_TEST_DIRNAME}/DefaultScriptInit.sh"
}

@test "DefaultScriptInit extracts --debug before -- and preserves --debug after --" {
  run "$BASH" -c '
    exec 3>&-
    unset BATS_VERSION __DefaultScriptInit_SOURCED
    source "$0" -a --debug --opt=val -- --debug pos1
    echo "DEBUG=$DEBUG"
    printf "ARG:%s\n" "$@"
  ' "$INIT_SCRIPT"

  [ "$status" -eq 0 ]
  [[ "$output" == *"DEBUG=1"* ]]
  [[ "$output" == *"ARG:-a"* ]]
  [[ "$output" == *"ARG:--opt"* ]]
  [[ "$output" == *"ARG:val"* ]]
  [[ "$output" == *"ARG:--"* ]]
  [[ "$output" == *"ARG:--debug"* ]]
  [[ "$output" == *"ARG:pos1"* ]]
}

@test "DefaultScriptInit fallback echoc formats tags, headerlines, and empty calls without external echoc" {
  run "$BASH" -c '
    exec 3>&-
    unset BATS_VERSION __DefaultScriptInit_SOURCED
    unset -f echoc 2>/dev/null || true
    # Strip any directory containing an external echoc executable from PATH
    CLEAN_PATH=""
    IFS=":" read -ra _dirs <<< "$PATH"
    for _d in "${_dirs[@]}"; do
      [[ -x "$_d/echoc" ]] || CLEAN_PATH="${CLEAN_PATH:+$CLEAN_PATH:}$_d"
    done
    export PATH="$CLEAN_PATH"
    export FORCE_COLOR=1
    export COLOR_MODE="on"

    source "$0"

    echoc :error: "Boom" :reset: " ok"
    COLUMNS=15 echoc :headerline: "Hi"
    echoc
  ' "$INIT_SCRIPT"

  [ "$status" -eq 0 ]
  [[ "$output" == *$'\033[1;31mBoom\033[0m ok'* || "$output" == *$'\033[0;31mBoom\033[0m ok'* || "$output" == *$'\033[31mBoom\033[0m ok'* ]]
  [[ "$output" == *$'\033[1;34m== Hi =========\033[0m'* ]]
}

@test "DefaultScriptInit prints error command and stack trace on failure when BATS_VERSION is unset" {
  run "$BASH" -c '
    exec 3>&-
    unset BATS_VERSION __DefaultScriptInit_SOURCED
    unset -f echoc 2>/dev/null || true
    CLEAN_PATH=""
    IFS=":" read -ra _dirs <<< "$PATH"
    for _d in "${_dirs[@]}"; do
      [[ -x "$_d/echoc" ]] || CLEAN_PATH="${CLEAN_PATH:+$CLEAN_PATH:}$_d"
    done
    export PATH="$CLEAN_PATH"
    export COLOR_MODE="off"
    source "$0"

    failing_leaf() {
      false
    }
    middle_caller() {
      failing_leaf
    }
    middle_caller
  ' "$INIT_SCRIPT"

  [ "$status" -eq 1 ]
  [[ "$output" == *'Error: command "false" exited with status 1'* ]]
  [[ "$output" == *"Stack trace:"* ]]
  [[ "$output" == *"at failing_leaf() in"* ]]
  [[ "$output" == *"at middle_caller() in"* ]]
}

@test "DefaultScriptInit normalizes positional flags, populates SCRIPT_DIR/SCRIPT_NAME, and allows later sourcing of Arguments.sh" {
  run "$BASH" -c '
    exec 3>&-
    unset BATS_VERSION __DefaultScriptInit_SOURCED
    export COLOR_MODE="off"
    source "$0" -xy --flag=123
    source "$(dirname "$0")/Arguments.sh"
    echo "COUNT=$#"
    echo "FIRST=$1"
    echo "SECOND=$2"
    echo "THIRD=$3"
    echo "FOURTH=$4"
    [[ -n "$SCRIPT_DIR" && -n "$SCRIPT_NAME" ]]
  ' "$INIT_SCRIPT"

  [ "$status" -eq 0 ]
  [[ "$output" == *"COUNT=4"* ]]
  [[ "$output" == *"FIRST=-x"* ]]
  [[ "$output" == *"SECOND=-y"* ]]
  [[ "$output" == *"THIRD=--flag"* ]]
  [[ "$output" == *"FOURTH=123"* ]]
}

@test "DefaultScriptInit --debug formats xtrace PS4 with basename only, timestamps, and color options" {
  run "$BASH" -c '
    exec 3>&-
    unset BATS_VERSION __DefaultScriptInit_SOURCED
    export COLOR_MODE="off"
    source "$0" --debug

    helper_fn() {
      true
    }
    helper_fn
  ' "$INIT_SCRIPT"

  [ "$status" -eq 0 ]
  # Top-level bash -c falls back to basename "main" with line number and ms timestamp
  local re_main='\+ \[[0-9,]+ms\] \[main:[0-9]+\] helper_fn'
  local re_src='\[DefaultScriptInit[.]sh:[0-9]+\]'
  [[ "$output" =~ $re_main ]]
  # Sourced script lines show basename only (no full directory path)
  [[ "$output" =~ $re_src ]]
  # No PS4 source bracket contains a directory path
  local re_dir_bracket='\[[^]]*/[^]]*:[0-9]+\]'
  [[ ! "$output" =~ $re_dir_bracket ]]
  # No ANSI color escapes when COLOR_MODE=off
  [[ "$output" != *$'\033[36m'* ]]
}

@test "DefaultScriptInit --debug colorizes PS4 prefix when COLOR_MODE=on" {
  run "$BASH" -c '
    exec 3>&-
    unset BATS_VERSION __DefaultScriptInit_SOURCED
    export COLOR_MODE="on"
    source "$0" --debug
    true
  ' "$INIT_SCRIPT"

  [ "$status" -eq 0 ]
  [[ "$output" == *$'\033[36m['* ]]
  [[ "$output" == *$'ms] [main:'*$'\033[0m true'* ]]
}
