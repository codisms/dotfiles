#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/Arguments.sh"
}

# --- Arguments::normalize ---

@test "Arguments::normalize explodes combined short flags" {
  local out
  Arguments::normalize out -asi

  [ "${#out[@]}" -eq 3 ]
  [ "${out[0]}" = "-a" ]
  [ "${out[1]}" = "-s" ]
  [ "${out[2]}" = "-i" ]
}

@test "Arguments::normalize leaves single short flags untouched" {
  local out
  Arguments::normalize out -a -b -c

  [ "${#out[@]}" -eq 3 ]
  [ "${out[0]}" = "-a" ]
  [ "${out[1]}" = "-b" ]
  [ "${out[2]}" = "-c" ]
}

@test "Arguments::normalize splits --flag=value into two arguments" {
  local out
  Arguments::normalize out --output=file.txt --format=json

  [ "${#out[@]}" -eq 4 ]
  [ "${out[0]}" = "--output" ]
  [ "${out[1]}" = "file.txt" ]
  [ "${out[2]}" = "--format" ]
  [ "${out[3]}" = "json" ]
}

@test "Arguments::normalize preserves equals signs inside the value of --flag=value" {
  local out
  Arguments::normalize out --env=KEY=VALUE=123

  [ "${#out[@]}" -eq 2 ]
  [ "${out[0]}" = "--env" ]
  [ "${out[1]}" = "KEY=VALUE=123" ]
}

@test "Arguments::normalize splits --flag= with empty value into flag and empty string" {
  local out
  Arguments::normalize out --empty=

  [ "${#out[@]}" -eq 2 ]
  [ "${out[0]}" = "--empty" ]
  [ "${out[1]}" = "" ]
}

@test "Arguments::normalize does not split malformed --=value into end-of-options marker" {
  local out
  Arguments::normalize out --=value -ab

  [ "${#out[@]}" -eq 3 ]
  [ "${out[0]}" = "--=value" ]
  [ "${out[1]}" = "-a" ]
  [ "${out[2]}" = "-b" ]
}

@test "Arguments::normalize preserves values with spaces" {
  local out
  Arguments::normalize out --message="hello world" -ab "my file.txt"

  [ "${#out[@]}" -eq 5 ]
  [ "${out[0]}" = "--message" ]
  [ "${out[1]}" = "hello world" ]
  [ "${out[2]}" = "-a" ]
  [ "${out[3]}" = "-b" ]
  [ "${out[4]}" = "my file.txt" ]
}

@test "Arguments::normalize stops processing flags after --" {
  local out
  Arguments::normalize out -ab -- -cd --foo=bar

  [ "${#out[@]}" -eq 5 ]
  [ "${out[0]}" = "-a" ]
  [ "${out[1]}" = "-b" ]
  [ "${out[2]}" = "--" ]
  [ "${out[3]}" = "-cd" ]
  [ "${out[4]}" = "--foo=bar" ]
}

@test "Arguments::normalize handles empty arguments cleanly" {
  local out
  Arguments::normalize out

  [ "${#out[@]}" -eq 0 ]
}

@test "Arguments::normalize handles standalone single dash (-)" {
  local out
  Arguments::normalize out -a - -b

  [ "${#out[@]}" -eq 3 ]
  [ "${out[0]}" = "-a" ]
  [ "${out[1]}" = "-" ]
  [ "${out[2]}" = "-b" ]
}

@test "Arguments::normalize overwrites existing contents in destination array" {
  local out=("stale" "data")
  Arguments::normalize out -xy

  [ "${#out[@]}" -eq 2 ]
  [ "${out[0]}" = "-x" ]
  [ "${out[1]}" = "-y" ]
}

@test "Arguments::normalize works inside a nested function without leaking globals" {
  inner_func() {
    local args
    Arguments::normalize args "$@"
    set -- "${args[@]}"
    unset args

    printf "%s\n" "$@"
  }

  run inner_func -ab --opt=1 pos1
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "-a" ]
  [ "${lines[1]}" = "-b" ]
  [ "${lines[2]}" = "--opt" ]
  [ "${lines[3]}" = "1" ]
  [ "${lines[4]}" = "pos1" ]
  [ -z "${args+x}" ]
}

@test "Arguments::normalize returns E_ARGS_USAGE when destination variable name is missing" {
  run Arguments::normalize
  [ "$status" -eq "$E_ARGS_USAGE" ]
}

# --- Arguments::get_value ---

@test "Arguments::get_value prints valid option value to stdout when -v is omitted" {
  run Arguments::get_value "--timeout" "15"
  [ "$status" -eq 0 ]
  [ "$output" = "15" ]

  run Arguments::get_value "-m" "hello world"
  [ "$status" -eq 0 ]
  [ "$output" = "hello world" ]
}

@test "Arguments::get_value populates -v / --value nameref without stdout" {
  local timeout="" msg="" stdout_capture=""

  stdout_capture=$(Arguments::get_value -v timeout "--timeout" "15")
  [ -z "$stdout_capture" ]
  Arguments::get_value -v timeout "--timeout" "15"
  [ "$timeout" = "15" ]

  Arguments::get_value --value=msg "-m" "hello world"
  [ "$msg" = "hello world" ]
}

@test "Arguments::get_value returns E_ARGS_MISSING_VALUE when value is empty or starts with -" {
  local val="untouched"

  run Arguments::get_value "--timeout" ""
  [ "$status" -eq "$E_ARGS_MISSING_VALUE" ]
  [[ "$output" == *"Argument for --timeout is missing"* ]]

  run Arguments::get_value -v val "--timeout" "--next-flag"
  [ "$status" -eq "$E_ARGS_MISSING_VALUE" ]
  [[ "$output" == *"Argument for --timeout is missing"* ]]

  run Arguments::get_value -q -v val "--timeout" "-q"
  [ "$status" -eq "$E_ARGS_MISSING_VALUE" ]
  [ -z "$output" ]
  [ "$val" = "untouched" ]
}

@test "Arguments::get_value accepts dash-prefixed values when --allow-dash is passed" {
  local offset=""
  Arguments::get_value --allow-dash -v offset "--offset" "-42"
  [ "$offset" = "-42" ]

  run Arguments::get_value --allow-dash "--offset" "-42"
  [ "$status" -eq 0 ]
  [ "$output" = "-42" ]
}

@test "Arguments::get_value returns E_ARGS_USAGE for bad options or missing arguments" {
  run Arguments::get_value --unknown-opt "--flag" "val"
  [ "$status" -eq "$E_ARGS_USAGE" ]

  run Arguments::get_value -v
  [ "$status" -eq "$E_ARGS_USAGE" ]

  run Arguments::get_value --value=
  [ "$status" -eq "$E_ARGS_USAGE" ]

  run Arguments::get_value "" "val"
  [ "$status" -eq "$E_ARGS_USAGE" ]

  run Arguments::get_value
  [ "$status" -eq "$E_ARGS_USAGE" ]
}
