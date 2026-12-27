#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/parent-procs"
  export COLOR_MODE="off"
}

@test "parent-procs defaults to \$\$ and includes itself as non-interactive" {
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" =~ ^PID[[:space:]]+PPID[[:space:]]+USER[[:space:]]+MODE[[:space:]]+ARGS$ ]]
  [[ "${lines[1]}" == *"non-interactive"* ]]
  [[ "${lines[1]}" == *"parent-procs"* ]]
}

@test "parent-procs accepts an explicit PID" {
  run "$SCRIPT" 1
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" =~ ^PID[[:space:]]+PPID[[:space:]]+USER[[:space:]]+MODE[[:space:]]+ARGS$ ]]
  [[ "${lines[1]}" =~ ^1[[:space:]]+0[[:space:]]+ ]]
}

@test "parent-procs displays help and rejects invalid arguments or missing PIDs" {
  run "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: parent-procs"* ]]

  run "$SCRIPT" not-a-pid
  [ "$status" -eq 1 ]

  run "$SCRIPT" 0
  [ "$status" -eq 1 ]

  run "$SCRIPT" 1 2
  [ "$status" -eq 1 ]

  run "$SCRIPT" 999999999
  [ "$status" -eq 1 ]
}
