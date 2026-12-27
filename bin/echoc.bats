#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/echoc"
  export COLOR_MODE="on"
  unset NO_COLOR
}

@test "echoc CLI prints help text and exits 0 with -h and --help" {
  run "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: echoc [OPTIONS]"* ]]
  [[ "$output" == *":color0: .. :color255:"* ]]
  [[ "$output" == *":rgb(R,G,B):"* ]]

  run "$SCRIPT" -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: echoc [OPTIONS]"* ]]
}

@test "echoc CLI forwards tokens, -n, --skip-reset, and -- to library function" {
  run "$SCRIPT" :green: "Hello"
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[0;32mHello\033[0m' ]

  local raw=""
  raw=$("$SCRIPT" -n --skip-reset :cyan: "NoNewline")
  [ "$raw" = $'\033[0;36mNoNewline' ]

  run "$SCRIPT" -- --test :red: "Literal"
  [ "$status" -eq 0 ]
  [ "$output" = $'--test\033[0;31mLiteral\033[0m' ]
}

@test "echoc CLI routes :error: and :warning: to stderr" {
  run --separate-stderr "$SCRIPT" :error: "CLI error"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$stderr" = $'\033[0;31mCLI error\033[0m' ]
}

@test "echoc CLI exits with error on unknown flags" {
  run --separate-stderr "$SCRIPT" --not-a-valid-flag "text"
  [ "$status" -ne 0 ]
  [[ "$stderr" == *"Unknown option: --not-a-valid-flag"* ]]
}

@test "echoc CLI --test renders all showcase sections across wide and narrow terminals" {
  COLUMNS=140 run "$SCRIPT" --test
  [ "$status" -eq 0 ]
  [[ "$output" == *"Named Foreground Colors"* ]]
  [[ "$output" == *"Named Background Colors"* ]]
  [[ "$output" == *"256-Color Palette"* ]]
  [[ "$output" == *"Truecolor RGB"* ]]
  [[ "$output" == *"Semantic Aliases & Header Lines"* ]]
  [[ "$output" == *"Text Modifiers & Underline Styles"* ]]
  [[ "$output" != *":lightgraybg:"* ]]

  # Narrow terminal fallback (single-column layout)
  COLUMNS=50 run "$SCRIPT" --test
  [ "$status" -eq 0 ]
  [[ "$output" == *"Named Foreground Colors"* ]]
  [[ "$output" == *"Text Modifiers & Underline Styles"* ]]
}
