#!/usr/bin/env bats
# shellcheck disable=SC2016

bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/TrapHooks.sh"
}

@test "TrapHooks::add executes EXIT hooks in LIFO order and preserves exit status" {
  run "$BASH" -c '
    source "$1"
    TrapHooks::add "echo first" EXIT
    TrapHooks::add "echo second" EXIT
    TrapHooks::add "echo third" EXIT
    exit 42
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 42 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[0]}" = "third" ]
  [ "${lines[1]}" = "second" ]
  [ "${lines[2]}" = "first" ]
}

@test "TrapHooks::add preserves pre-existing trap handlers and runs them last" {
  run "$BASH" -c '
    trap "echo legacy_trap" EXIT
    source "$1"
    TrapHooks::add "echo hook_one" EXIT
    TrapHooks::add "echo hook_two" EXIT
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[0]}" = "hook_two" ]
  [ "${lines[1]}" = "hook_one" ]
  [ "${lines[2]}" = "legacy_trap" ]
}

@test "TrapHooks::add supports ERR traps and preserves failing exit code" {
  run "$BASH" -c '
    set -eE
    source "$1"
    TrapHooks::add "echo err_hook_1" ERR
    TrapHooks::add "echo err_hook_2" ERR
    false
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 1 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "err_hook_2" ]
  [ "${lines[1]}" = "err_hook_1" ]
}

@test "TrapHooks::add preserves original exit status across multiple ERR hooks" {
  run "$BASH" -c '
    set -eE
    source "$1"
    TrapHooks::add "echo \"hook1_saw=\$?\"" ERR
    TrapHooks::add "echo \"hook2_saw=\$?\"" ERR
    (exit 42)
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 42 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "hook2_saw=42" ]
  [ "${lines[1]}" = "hook1_saw=42" ]
}

@test "TrapHooks::add preserves BASH_COMMAND in pre-existing and added ERR hooks" {
  run "$BASH" -c '
    set -eE
    trap "echo \"legacy_cmd=\$BASH_COMMAND legacy_rc=\$?\"" ERR
    source "$1"
    TrapHooks::add "echo \"added_cmd=\$BASH_COMMAND added_rc=\$?\"" ERR
    fail_with_23() { return 23; }
    fail_with_23
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 23 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "added_cmd=return 23 added_rc=23" ]
  [ "${lines[1]}" = "legacy_cmd=return 23 legacy_rc=23" ]
}

@test "TrapHooks::add safely preserves BASH_COMMAND containing single quotes, double quotes, and special characters" {
  run "$BASH" -c '
    set -eE
    trap '\''printf "legacy_cmd=%s\n" "$BASH_COMMAND"'\'' ERR
    source "$1"
    TrapHooks::add '\''printf "hook_cmd=%s\n" "${BASH_COMMAND}"'\'' ERR
    bash -c "printf '\''%s'\'' \"\"; exit 19"
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 19 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = 'hook_cmd=bash -c "printf '\''%s'\'' \"\"; exit 19"' ]
  [ "${lines[1]}" = 'legacy_cmd=bash -c "printf '\''%s'\'' \"\"; exit 19"' ]
}

@test "TrapHooks::add integrates with Error::init and reports true failing command and exit code" {
  run env NO_COLOR=1 "$BASH" -c '
    set -eEuo pipefail
    source "$1"
    source "$2"
    Error::init
    TrapHooks::add "echo custom_notifier_ran" ERR

    failing_step() {
      bash -c "echo '\''boom'\''; exit 7"
    }

    failing_step
  ' _ "${BATS_TEST_DIRNAME}/Error.sh" "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 7 ]
  [[ "$output" == *"custom_notifier_ran"* ]]
  [[ "$output" == *'Error: command "bash -c "echo '\''boom'\''; exit 7"" exited with status 7'* ]]
  [[ "$output" == *"Exit code 7"* ]]
}

@test "TrapHooks::add installs INT trap once and runs multiple INT hooks in LIFO order" {
  run "$BASH" -c '
    source "$1"
    TrapHooks::add "echo int_1" INT
    TrapHooks::add "echo int_2" SIGINT
    [ "${_TRAP_HOOKS_INSTALLED[INT]}" -eq 1 ]
    [ "${#_TRAP_HOOKS_INT[@]}" -eq 2 ]
    kill -s INT $$
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "int_2" ]
  [ "${lines[1]}" = "int_1" ]
}

@test "TrapHooks::add supports lowercase signal names and SIG prefixes" {
  run "$BASH" -c '
    source "$1"
    TrapHooks::add "echo sig_exit" sigexit
    TrapHooks::add "echo term_hook" sigterm
    [ "${_TRAP_HOOKS_INSTALLED[EXIT]}" -eq 1 ]
    [ "${_TRAP_HOOKS_INSTALLED[TERM]}" -eq 1 ]
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [ "${lines[0]}" = "sig_exit" ]
}

@test "TrapHooks::add runs all remaining hooks under set -euo pipefail even if one hook fails" {
  run "$BASH" -c '
    set -euo pipefail
    source "$1"
    TrapHooks::add "echo cleanup_succeeded" EXIT
    TrapHooks::add "false" EXIT
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [ "${lines[0]}" = "cleanup_succeeded" ]
}

@test "TrapHooks::add accepts commands containing flags without needing --" {
  run "$BASH" -c '
    source "$1"
    TrapHooks::add "printf \"%s\n\" -n --flag" EXIT
  ' _ "${BATS_TEST_DIRNAME}/TrapHooks.sh"

  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "-n" ]
  [ "${lines[1]}" = "--flag" ]
}

@test "TrapHooks::add returns E_TRAP_USAGE and E_TRAP_UNSUPPORTED on invalid arguments" {
  run TrapHooks::add
  [ "$status" -eq "$E_TRAP_USAGE" ]

  run TrapHooks::add "echo hi"
  [ "$status" -eq "$E_TRAP_USAGE" ]

  run TrapHooks::add --unknown-flag "echo hi" EXIT
  [ "$status" -eq "$E_TRAP_USAGE" ]

  run TrapHooks::add "echo hi" INVALID_SIG
  [ "$status" -eq "$E_TRAP_UNSUPPORTED" ]
  [[ "$output" == *"Unsupported trap signal"* ]]

  run TrapHooks::add -q "echo hi" INVALID_SIG
  [ "$status" -eq "$E_TRAP_UNSUPPORTED" ]
  [ -z "$output" ]
}
