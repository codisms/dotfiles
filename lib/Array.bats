#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/Array.sh"
}

@test "Array::contains returns 0 when target exists and E_ARRAY_NOT_FOUND when absent" {
  local items=("apple" "banana" "cherry")

  run Array::contains "banana" "${items[@]}"
  [ "$status" -eq 0 ]

  run Array::contains "grape" "${items[@]}"
  [ "$status" -eq "$E_ARRAY_NOT_FOUND" ]
}

@test "Array::contains returns E_ARRAY_NOT_FOUND when searching an empty list" {
  local empty=()

  run Array::contains "needle" ${empty[@]+"${empty[@]}"}
  [ "$status" -eq "$E_ARRAY_NOT_FOUND" ]
}

@test "Array::contains handles empty string targets and elements with spaces or globs" {
  local items=("hello world" "*.txt" "")

  run Array::contains "hello world" "${items[@]}"
  [ "$status" -eq 0 ]

  run Array::contains "*.txt" "${items[@]}"
  [ "$status" -eq 0 ]

  run Array::contains "*" "${items[@]}"
  [ "$status" -eq "$E_ARRAY_NOT_FOUND" ]

  run Array::contains "" "${items[@]}"
  [ "$status" -eq 0 ]
}

@test "Array::contains handles flag-like target values without needing --" {
  local flags=("-q" "--verbose" "-n")

  run Array::contains "-q" "${flags[@]}"
  [ "$status" -eq 0 ]

  run Array::contains "--verbose" "${flags[@]}"
  [ "$status" -eq 0 ]

  run Array::contains -- "--ignore-case" "--ignore-case" "other"
  [ "$status" -eq 0 ]
}

@test "Array::contains supports --ignore-case" {
  local items=("macOS" "Linux")

  run Array::contains "macos" "${items[@]}"
  [ "$status" -eq "$E_ARRAY_NOT_FOUND" ]

  run Array::contains --ignore-case "macos" "${items[@]}"
  [ "$status" -eq 0 ]
}

@test "Array::contains returns E_ARRAY_USAGE when called with no arguments" {
  run Array::contains
  [ "$status" -eq "$E_ARRAY_USAGE" ]

  run Array::contains --ignore-case
  [ "$status" -eq "$E_ARRAY_USAGE" ]
}

@test "Array::contains does not leak loop variables into caller scope" {
  unset element l_element
  Array::contains "b" "a" "b" "c"
  [ -z "${element+x}" ]
  [ -z "${l_element+x}" ]
}
