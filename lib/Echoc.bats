#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/Echoc.sh"
  export COLOR_MODE="on"
  unset NO_COLOR
}

@test "echoc emits ANSI color and reset codes when COLOR_MODE=on" {
  run echoc "Hello " :red: "World"
  [ "$status" -eq 0 ]
  [ "$output" = $'Hello \033[0;31mWorld\033[0m' ]
}

@test "echoc is case-insensitive for inline :TAG: tokens" {
  run echoc :BOLD: :Green: "Success" :RESET:
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[1m\033[0;32mSuccess\033[0m\033[0m' ]
}

@test "echoc strips ANSI codes when COLOR_MODE=off" {
  COLOR_MODE="off"
  run echoc :error: "Error:" :reset: " Something failed"
  [ "$status" -eq 0 ]
  [ "$output" = "Error: Something failed" ]
}

@test "echoc auto mode suppresses colors in non-TTY subshells and respects NO_COLOR" {
  COLOR_MODE="auto"
  run echoc :green: "Plain in pipe"
  [ "$status" -eq 0 ]
  [ "$output" = "Plain in pipe" ]

  COLOR_MODE="invalid_mode"
  NO_COLOR=1
  run echoc :green: "Fallback to auto"
  [ "$status" -eq 0 ]
  [ "$output" = "Fallback to auto" ]
}

@test "echoc supports semantic aliases (:header:, :warning:, :debug:)" {
  run echoc :header: "Title" :warning: "Warn" :debug: "Trace"
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[1;34mTitle\033[0;33mWarn\033[1;30mTrace\033[0m' ]
}

@test "echoc routes :error:, :warning:, and :warn: lines to stderr and leaves stdout empty" {
  run --separate-stderr echoc :error: "Fatal error"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$stderr" = $'\033[0;31mFatal error\033[0m' ]

  run --separate-stderr echoc "Prefix " :WARNING: "Check config" :reset: "!"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$stderr" = $'Prefix \033[0;33mCheck config\033[0m!\033[0m' ]

  run --separate-stderr echoc -n --skip-reset :warn: "Short warn"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$stderr" = $'\033[0;33mShort warn' ]
}

@test "echoc keeps non-error/warning tags on stdout" {
  run --separate-stderr echoc :header: "Section" :info: "Details" :debug: "Trace"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
  [ "$output" = $'\033[1;34mSection\033[39;49;22mDetails\033[1;30mTrace\033[0m' ]
}

@test "echoc passes unrecognized :tag: tokens through as literal text" {
  run echoc "Time is " :12pm: " now"
  [ "$status" -eq 0 ]
  [ "$output" = $'Time is :12pm: now\033[0m' ]
}

@test "echoc -n / --skip-newline omits trailing newline and --skip-reset omits reset code" {
  local raw=""
  raw=$(echoc -n --skip-reset :cyan: "NoNewlineOrReset")
  [ "$raw" = $'\033[0;36mNoNewlineOrReset' ]
}

@test "Echoc::get_cols reads COLUMNS and falls back cleanly" {
  COLUMNS=84
  run Echoc::get_cols
  [ "$status" -eq 0 ]
  [ "$output" = "84" ]

  COLUMNS=""
  run env -u COLUMNS perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV' -- \
    bash -c 'source "$1"; Echoc::get_cols 120' _ "${BATS_TEST_DIRNAME}/Echoc.sh"
  [ "$status" -eq 0 ]
  [ "$output" = "120" ]
}

@test "echoc :headerline: builds a banner matching COLUMNS width" {
  COLUMNS=20
  run echoc :headerline: "Section"
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[1;34m== Section =========\033[0m' ]

  COLUMNS=10
  run echoc :headerline:
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[1;34m==========\033[0m' ]
}

@test "echoc returns E_ECHOC_USAGE when mixing :headerline: with other tags" {
  run echoc :headerline: "Title" :red: "Bad"
  [ "$status" -eq "$E_ECHOC_USAGE" ]
  [[ "$output" == *"Cannot send other color commands with a header line"* ]]
}

@test "echoc stops option parsing after --" {
  run echoc -- -n :green: "Literal -n"
  [ "$status" -eq 0 ]
  [ "$output" = $'-n\033[0;32mLiteral -n\033[0m' ]
}

@test "echoc works safely under set -euo pipefail with unset COLOR_MODE and empty args" {
  unset COLOR_MODE
  run bash -c 'set -euo pipefail; source "$1"; echoc' _ "${BATS_TEST_DIRNAME}/Echoc.sh"
  [ "$status" -eq 0 ]
}

@test "echoc emits colors for stderr tags when FD 2 is buffered and _BL_ERR_FD is a TTY" {
  [[ -r /dev/tty && -w /dev/tty ]] || skip "No /dev/tty available"

  run env -u NO_COLOR COLOR_MODE="auto" bash -c '
    source "$1"
    exec {_BL_ERR_FD}<>/dev/tty
    tmp_buf=$(mktemp)
    exec 2>"$tmp_buf"

    echoc :warning: "Buffered warning"
    echoc :error: "Buffered error"

    exec 2>&- {_BL_ERR_FD}>&-
    cat "$tmp_buf"
    rm -f "$tmp_buf"
  ' _ "${BATS_TEST_DIRNAME}/Echoc.sh"

  [ "$status" -eq 0 ]
  [[ "$output" == *$'\033[0;33mBuffered warning\033[0m'* ]]
  [[ "$output" == *$'\033[0;31mBuffered error\033[0m'* ]]
}

@test "echoc supports 256-color foreground (:colorN:) and background (:colorNbg:) tags" {
  run echoc :color1: "Red256" :color01: "Pad2" :color001: "Pad3" :color123bg: "Bg123" :reset:
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[38;5;1mRed256\033[38;5;1mPad2\033[38;5;1mPad3\033[48;5;123mBg123\033[0m\033[0m' ]

  # Out-of-range or non-numeric 256-color tags pass through as literal text
  run echoc :color256: " " :colorXX:
  [ "$status" -eq 0 ]
  [ "$output" = $':color256: :colorXX:\033[0m' ]
}

@test "echoc supports RGB decimal (:rgb(r,g,b):) and hex (:#rrggbb: / :#rgb:) foreground and background tags" {
  run echoc ":rgb(255,128,0):" "Orange" ":rgb(10,20,30)bg:" "DarkBg"
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[38;2;255;128;0mOrange\033[48;2;10;20;30mDarkBg\033[0m' ]

  run echoc ":#FF8000:" "Hex6" ":#0f8bg:" "Hex3Bg"
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[38;2;255;128;0mHex6\033[48;2;0;255;136mHex3Bg\033[0m' ]

  # Out-of-range RGB values (>255) pass through as literal text
  run echoc ":rgb(256,0,0):" "InvalidRGB"
  [ "$status" -eq 0 ]
  [ "$output" = $':rgb(256,0,0):InvalidRGB\033[0m' ]
}

@test "echoc strips 256-color and RGB codes when COLOR_MODE=off and handles uppercase tags" {
  COLOR_MODE="off"
  run echoc :color42: "Plain256" ":RGB(12,34,56):" "PlainRGB" ":#ABCDEF:" "PlainHex"
  [ "$status" -eq 0 ]
  [ "$output" = "Plain256PlainRGBPlainHex" ]

  COLOR_MODE="on"
  run echoc :COLOR042BG: ":RGB(12,34,56):" ":#ABCDEF:" "MixedCase"
  [ "$status" -eq 0 ]
  [ "$output" = $'\033[48;5;42m\033[38;2;12;34;56m\033[38;2;171;205;239mMixedCase\033[0m' ]
}
