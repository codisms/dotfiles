#!/usr/bin/env bats

setup() {
  LIB_PATH="${BATS_TEST_DIRNAME}/Error.sh"
  RED=$'\033[31m'
  RESET=$'\033[0m'
}

@test "Error::init successful command stderr passes through uncolored" {
  run env FORCE_COLOR=1 bash -c '
    set -eEuo pipefail
    source "$1"
    Error::init

    echo "harmless warning" >&2
    echo "stdout ok"
  ' _ "$LIB_PATH"

  [ "$status" -eq 0 ]
  [[ "$output" == *"harmless warning"* ]]
  [[ "$output" == *"stdout ok"* ]]
  [[ "$output" != *"$RED"* ]]
}

@test "Error::init failing command prints colored error summary and stack trace without coloring command stderr" {
  run env FORCE_COLOR=1 bash -c '
    set -eEuo pipefail
    source "$1"
    Error::init

    inner_fn() {
      bash -c "echo boom detail >&2; exit 42"
    }

    outer_fn() {
      inner_fn
    }

    outer_fn
  ' _ "$LIB_PATH"

  local expected_cmd='Error: command "bash -c "echo boom detail >&2; exit 42"" exited with status 42'

  [ "$status" -eq 42 ]
  [[ "$output" == *"boom detail"* ]]
  [[ "$output" != *"${RED}boom detail${RESET}"* ]]
  [[ "$output" == *"${RED}${expected_cmd}${RESET}"* ]]
  [[ "$output" == *"Stack trace:"* ]]
  [[ "$output" == *"at inner_fn()"* ]]
  [[ "$output" == *"at outer_fn()"* ]]
}

@test "Error::init handled failure inside conditional does not trigger ERR trap" {
  run env FORCE_COLOR=1 bash -c '
    set -eEuo pipefail
    source "$1"
    Error::init

    if ! (echo "expected probe failure" >&2; exit 1); then
      echo "recovered"
    fi
  ' _ "$LIB_PATH"

  [ "$status" -eq 0 ]
  [[ "$output" == *"expected probe failure"* ]]
  [[ "$output" != *"$RED"* ]]
  [[ "$output" == *"recovered"* ]]
}

@test "Error::init piped stderr without FORCE_COLOR emits no ANSI codes" {
  run env -u FORCE_COLOR -u CLICOLOR_FORCE bash -c '
    set -eEuo pipefail
    source "$1"
    Error::init

    echo "plain error" >&2
    false
  ' _ "$LIB_PATH"

  [ "$status" -eq 1 ]
  [[ "$output" == *"plain error"* ]]
  [[ "$output" == *'Error: command "false" exited with status 1'* ]]
  [[ "$output" != *"$RED"* ]]
}

@test "Error::init NO_COLOR overrides FORCE_COLOR and disables ANSI codes" {
  run env FORCE_COLOR=1 NO_COLOR=1 bash -c '
    set -eEuo pipefail
    source "$1"
    Error::init

    echo "no color error" >&2
    false
  ' _ "$LIB_PATH"

  [ "$status" -eq 1 ]
  [[ "$output" == *"no color error"* ]]
  [[ "$output" == *'Error: command "false" exited with status 1'* ]]
  [[ "$output" != *"$RED"* ]]
}

@test "Error::init does not alter caller shell options" {
  run bash -c '
    set +eEuo pipefail
    set +T
    source "$1"
    Error::init

    [[ $- != *e* && $- != *E* && $- != *T* && $- != *u* ]]
    [[ "$(set +o)" == *"set +o pipefail"* ]]
  ' _ "$LIB_PATH"

  [ "$status" -eq 0 ]
}

@test "Error::init delegates error formatting to echoc when available" {
  ECHOC_PATH="${BATS_TEST_DIRNAME}/Echoc.sh"

  run env FORCE_COLOR=1 COLOR_MODE="on" bash -c '
    set -eEuo pipefail
    source "$1"
    source "$2"
    Error::init

    false
  ' _ "$LIB_PATH" "$ECHOC_PATH"

  [ "$status" -eq 1 ]
  [[ "$output" == *'Error: command "false" exited with status 1'* ]]
  [[ "$output" == *"Stack trace:"* ]]
  [[ "$output" == *$'\033['*'Error: command "false" exited with status 1'*$'\033[0m'* ]]
}
