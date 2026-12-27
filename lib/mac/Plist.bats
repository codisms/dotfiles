#!/usr/bin/env bats

setup() {
  source "${BATS_TEST_DIRNAME}/Plist.sh"

  PLIST_FILE="$BATS_TEST_TMPDIR/test.plist"
  /usr/libexec/PlistBuddy -c "Add :AppName string 'TestApp'" "$PLIST_FILE" > /dev/null
}

@test "Plist::get reads an existing key" {
  run Plist::get "$PLIST_FILE" AppName
  [ "$status" -eq 0 ]
  [ "$output" = "TestApp" ]
}

@test "Plist::get accepts keys with a leading colon" {
  run Plist::get "$PLIST_FILE" :AppName
  [ "$status" -eq 0 ]
  [ "$output" = "TestApp" ]
}

@test "Plist::get returns E_PLIST_NOT_FOUND for a missing key" {
  run Plist::get "$PLIST_FILE" NonExistentKey
  [ "$status" -eq "$E_PLIST_NOT_FOUND" ]
  [ -z "$output" ]
}

@test "Plist::get returns E_PLIST_NO_FILE when file is missing and -q suppresses stderr" {
  run Plist::get "$BATS_TEST_TMPDIR/missing.plist" AppName
  [ "$status" -eq "$E_PLIST_NO_FILE" ]
  [[ "$output" == *"Plist file not found"* ]]

  run Plist::get "$BATS_TEST_TMPDIR/missing.plist" AppName -q
  [ "$status" -eq "$E_PLIST_NO_FILE" ]
  [ -z "$output" ]
}

@test "Plist::get returns E_PLIST_USAGE for missing arguments, bad flags, or invalid var names" {
  run Plist::get
  [ "$status" -eq "$E_PLIST_USAGE" ]

  run Plist::get "$PLIST_FILE"
  [ "$status" -eq "$E_PLIST_USAGE" ]

  run Plist::get --unknown-flag "$PLIST_FILE" AppName
  [ "$status" -eq "$E_PLIST_USAGE" ]

  run Plist::get "$PLIST_FILE" AppName --unknown-flag
  [ "$status" -eq "$E_PLIST_USAGE" ]

  run Plist::get -t
  [ "$status" -eq "$E_PLIST_USAGE" ]

  run Plist::get -v
  [ "$status" -eq "$E_PLIST_USAGE" ]

  run Plist::get -t "123_invalid" "$PLIST_FILE" AppName
  [ "$status" -eq "$E_PLIST_USAGE" ]

  run Plist::get -v "l_reserved" "$PLIST_FILE" AppName
  [ "$status" -eq "$E_PLIST_USAGE" ]

  run Plist::get -t "_o_reserved" "$PLIST_FILE" AppName
  [ "$status" -eq "$E_PLIST_USAGE" ]
}

@test "Plist::get returns E_PLIST_CMD_ERR on malformed plist files" {
  local bad_plist="$BATS_TEST_TMPDIR/corrupt.plist"
  printf 'not valid xml or binary plist' > "$bad_plist"

  run Plist::get -q "$bad_plist" AppName
  [ "$status" -eq "$E_PLIST_CMD_ERR" ]
  [ -z "$output" ]
}

@test "Plist::get populates type and value namerefs in any option position without stdout" {
  Plist::set "$PLIST_FILE" "flag_bool" bool true
  Plist::set "$PLIST_FILE" "count_int" integer 42
  Plist::set "$PLIST_FILE" "ratio_real" real 3.14
  Plist::set "$PLIST_FILE" "sub_dict" dict
  Plist::set "$PLIST_FILE" "sub_arr" array

  local got_type="" got_val="" stdout_capture=""

  # Options at the beginning
  stdout_capture=$(Plist::get -t got_type "$PLIST_FILE" AppName)
  [ -z "$stdout_capture" ]
  Plist::get -t got_type "$PLIST_FILE" AppName
  [ "$got_type" = "string" ]

  # Options in between positional arguments
  Plist::get "$PLIST_FILE" -v got_val AppName
  [ "$got_val" = "TestApp" ]

  # Options at the end (short and long forms)
  Plist::get "$PLIST_FILE" flag_bool --type got_type --value got_val
  [ "$got_type" = "bool" ]
  [ "$got_val" = "true" ]

  # Mixed positions with --type= and --value=
  Plist::get --type=got_type "$PLIST_FILE" count_int --value=got_val
  [ "$got_type" = "integer" ]
  [ "$got_val" = "42" ]

  Plist::get "$PLIST_FILE" ratio_real -t got_type -v got_val
  [ "$got_type" = "real" ]
  [[ "$got_val" == 3.14* ]]

  Plist::get "$PLIST_FILE" sub_dict -t got_type
  [ "$got_type" = "dict" ]

  Plist::get "$PLIST_FILE" sub_arr -t got_type
  [ "$got_type" = "array" ]
}

@test "Plist::set sets and normalizes boolean values and supports negative numbers" {
  run Plist::set "$PLIST_FILE" "test_bool" boolean yes
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "test_bool"
  [ "$status" -eq 0 ]
  [ "$output" = "true" ]

  run Plist::set "$PLIST_FILE" "neg_int" integer "-42" -q
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "neg_int"
  [ "$output" = "-42" ]
}

@test "Plist::set returns E_PLIST_INVALID_VALUE for invalid boolean, integer, and real values" {
  run Plist::set "$PLIST_FILE" "bad_bool" bool "maybe"
  [ "$status" -eq "$E_PLIST_INVALID_VALUE" ]

  run Plist::set -q "$PLIST_FILE" "bad_int" integer "12.34"
  [ "$status" -eq "$E_PLIST_INVALID_VALUE" ]
  [ -z "$output" ]

  run Plist::set "$PLIST_FILE" "bad_real" real "not_a_number"
  [ "$status" -eq "$E_PLIST_INVALID_VALUE" ]
}

@test "Plist::set returns E_PLIST_INVALID_TYPE for unsupported types" {
  run Plist::set "$PLIST_FILE" "bad_type" unknown_type "val"
  [ "$status" -eq "$E_PLIST_INVALID_TYPE" ]

  run Plist::set -q "$PLIST_FILE" "bad_type" unknown_type "val"
  [ "$status" -eq "$E_PLIST_INVALID_TYPE" ]
  [ -z "$output" ]
}

@test "Plist::set returns E_PLIST_USAGE when arguments are missing or options are unknown" {
  run Plist::set "$PLIST_FILE" "test_key" string
  [ "$status" -eq "$E_PLIST_USAGE" ]
  [[ "$output" == *"Missing value"* ]]

  run Plist::set -q "$PLIST_FILE" "test_key" string
  [ "$status" -eq "$E_PLIST_USAGE" ]
  [ -z "$output" ]

  run Plist::set --bad-opt "$PLIST_FILE" "test_key" string "val"
  [ "$status" -eq "$E_PLIST_USAGE" ]
}

@test "Plist::set supports empty string values" {
  run Plist::set "$PLIST_FILE" "empty_str" string ""
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "empty_str"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "Plist::delete removes an existing key" {
  Plist::set "$PLIST_FILE" "temp_key" string "hello"

  run Plist::delete "$PLIST_FILE" "temp_key"
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "temp_key"
  [ "$status" -eq "$E_PLIST_NOT_FOUND" ]
}

@test "Plist::delete returns E_PLIST_NOT_FOUND, E_PLIST_NO_FILE, and E_PLIST_USAGE appropriately" {
  run Plist::delete "$PLIST_FILE" "does_not_exist"
  [ "$status" -eq "$E_PLIST_NOT_FOUND" ]
  [[ "$output" == *"Does Not Exist"* ]]

  run Plist::delete "$PLIST_FILE" "does_not_exist" -q
  [ "$status" -eq "$E_PLIST_NOT_FOUND" ]
  [ -z "$output" ]

  run Plist::delete -q "$BATS_TEST_TMPDIR/missing.plist" "AppName"
  [ "$status" -eq "$E_PLIST_NO_FILE" ]
  [ -z "$output" ]

  run Plist::delete "$PLIST_FILE"
  [ "$status" -eq "$E_PLIST_USAGE" ]
}

@test "Plist::set and Plist::delete manage dictionaries and nested keys" {
  run Plist::set "$PLIST_FILE" "test_dict" dict
  [ "$status" -eq 0 ]

  Plist::set "$PLIST_FILE" "test_dict:key1" string "abc"
  Plist::set "$PLIST_FILE" "test_dict:key2" bool 1
  Plist::set "$PLIST_FILE" "test_dict:key3" integer 123

  run Plist::get "$PLIST_FILE" "test_dict:key1"
  [ "$output" = "abc" ]

  run Plist::get "$PLIST_FILE" "test_dict:key2"
  [ "$output" = "true" ]

  run Plist::get "$PLIST_FILE" "test_dict:key3"
  [ "$output" = "123" ]

  run Plist::delete "$PLIST_FILE" "test_dict:key2"
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "test_dict:key2"
  [ "$status" -eq "$E_PLIST_NOT_FOUND" ]

  run Plist::delete "$PLIST_FILE" "test_dict"
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "test_dict"
  [ "$status" -eq "$E_PLIST_NOT_FOUND" ]
}

@test "Plist::set and Plist::delete manage arrays and indexed elements" {
  run Plist::set "$PLIST_FILE" "test_array" array
  [ "$status" -eq 0 ]

  Plist::set "$PLIST_FILE" "test_array:" string "abc"
  Plist::set "$PLIST_FILE" "test_array:" bool 1
  Plist::set "$PLIST_FILE" "test_array:" integer 123

  run Plist::get "$PLIST_FILE" "test_array:0"
  [ "$output" = "abc" ]

  run Plist::get "$PLIST_FILE" "test_array:1"
  [ "$output" = "true" ]

  run Plist::get "$PLIST_FILE" "test_array:2"
  [ "$output" = "123" ]

  # Delete index 1 ("true"), shifting index 2 ("123") down to index 1
  run Plist::delete "$PLIST_FILE" "test_array:1"
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "test_array:1"
  [ "$output" = "123" ]

  run Plist::delete "$PLIST_FILE" "test_array"
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "test_array"
  [ "$status" -eq "$E_PLIST_NOT_FOUND" ]
}

@test "Plist::print and Plist::dump output standard and XML formats and return E_PLIST_* codes" {
  run Plist::print "$PLIST_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"AppName = TestApp"* ]]

  run Plist::dump "$PLIST_FILE" --xml
  [ "$status" -eq 0 ]
  [[ "$output" == *"<key>AppName</key>"* ]]
  [[ "$output" == *"<string>TestApp</string>"* ]]

  run Plist::print -q "$BATS_TEST_TMPDIR/missing.plist"
  [ "$status" -eq "$E_PLIST_NO_FILE" ]
  [ -z "$output" ]

  run Plist::dump
  [ "$status" -eq "$E_PLIST_USAGE" ]
}

@test "Plist::set returns E_PLIST_EXISTS when adding a duplicate dict or array" {
  run Plist::set "$PLIST_FILE" "dup_dict" dict
  [ "$status" -eq 0 ]

  run Plist::set -q "$PLIST_FILE" "dup_dict" dict
  [ "$status" -eq "$E_PLIST_EXISTS" ]
  [ -z "$output" ]
}

@test "Plist::set updates an existing empty-string key without failing" {
  run Plist::set "$PLIST_FILE" "empty_then_full" string ""
  [ "$status" -eq 0 ]

  run Plist::set "$PLIST_FILE" "empty_then_full" string "updated_value"
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" "empty_then_full"
  [ "$status" -eq 0 ]
  [ "$output" = "updated_value" ]
}

@test "Plist::set allows Set when value maps to existing key type" {
  Plist::set "$PLIST_FILE" "num_real" real "1.5"
  Plist::set "$PLIST_FILE" "num_int" integer "10"
  Plist::set "$PLIST_FILE" "flag_bool" bool "false"
  Plist::set "$PLIST_FILE" "text_str" string "initial"

  # integer -> real
  run Plist::set "$PLIST_FILE" "num_real" integer "5"
  [ "$status" -eq 0 ]
  run Plist::get "$PLIST_FILE" "num_real"
  [[ "$output" == 5* ]]

  # numeric string -> integer
  run Plist::set "$PLIST_FILE" "num_int" string "25"
  [ "$status" -eq 0 ]
  run Plist::get "$PLIST_FILE" "num_int"
  [ "$output" = "25" ]

  # integer 1 / boolean string -> bool
  run Plist::set "$PLIST_FILE" "flag_bool" integer "1"
  [ "$status" -eq 0 ]
  run Plist::get "$PLIST_FILE" "flag_bool"
  [ "$output" = "true" ]

  # integer / bool -> string
  run Plist::set "$PLIST_FILE" "text_str" integer "99"
  [ "$status" -eq 0 ]
  run Plist::get "$PLIST_FILE" "text_str"
  [ "$output" = "99" ]
}

@test "Plist::set returns E_PLIST_TYPE_MISMATCH when Set value cannot map to existing key type" {
  Plist::set "$PLIST_FILE" "strict_int" integer "10"
  Plist::set "$PLIST_FILE" "strict_bool" bool "true"
  Plist::set "$PLIST_FILE" "strict_dict" dict

  # Fractional real cannot map to integer
  run Plist::set "$PLIST_FILE" "strict_int" real "3.14"
  [ "$status" -eq "$E_PLIST_TYPE_MISMATCH" ]
  [[ "$output" == *"Cannot set value"* ]]

  # Non-boolean string cannot map to bool (with -q suppressing stderr)
  run Plist::set -q "$PLIST_FILE" "strict_bool" string "not_a_bool"
  [ "$status" -eq "$E_PLIST_TYPE_MISMATCH" ]
  [ -z "$output" ]

  # Scalar cannot overwrite an existing dict or array
  run Plist::set -q "$PLIST_FILE" "strict_dict" string "hello"
  [ "$status" -eq "$E_PLIST_TYPE_MISMATCH" ]
  [ -z "$output" ]
}

@test "Plist::set handles date, rejects data, and Plist::get reads both types" {
  run Plist::set "$PLIST_FILE" "created_at" date "12/09/2026 06:40:00"
  [ "$status" -eq 0 ]

  local got_type="" got_val="" expected_local=""
  expected_local=$(/bin/date -j -f "%m/%d/%Y %H:%M:%S" "12/09/2026 06:40:00" '+%a %b %d %H:%M:%S %Z %Y')

  Plist::get "$PLIST_FILE" "created_at" -t got_type -v got_val
  [ "$got_type" = "date" ]
  [ "$got_val" = "$expected_local" ]

  # Also verify date-only format "MM/DD/YYYY" defaults to 00:00:00
  run Plist::set "$PLIST_FILE" "date_only" date "12/09/2026"
  [ "$status" -eq 0 ]

  local expected_midnight=""
  expected_midnight=$(/bin/date -j -f "%m/%d/%Y %H:%M:%S" "12/09/2026 00:00:00" '+%a %b %d %H:%M:%S %Z %Y')
  Plist::get "$PLIST_FILE" "date_only" -t got_type -v got_val
  [ "$got_type" = "date" ]
  [ "$got_val" = "$expected_midnight" ]

  run Plist::set -q "$PLIST_FILE" "bad_date" date "not_a_valid_date_xyz"
  [ "$status" -eq "$E_PLIST_INVALID_VALUE" ]
  [ -z "$output" ]

  # Plist::set should reject 'data' as an unsupported write type
  run Plist::set -q "$PLIST_FILE" "raw_blob" data "hello_blob"
  [ "$status" -eq "$E_PLIST_INVALID_TYPE" ]
  [ -z "$output" ]

  # Insert a data key via plutil to verify Plist::get still reads data types
  local b64_blob
  b64_blob=$(printf '%s' "hello_blob" | base64)
  /usr/bin/plutil -insert "raw_blob" -data "$b64_blob" "$PLIST_FILE"

  Plist::get "$PLIST_FILE" "raw_blob" -t got_type -v got_val
  [ "$got_type" = "data" ]
  [[ "$got_val" == *"hello_blob"* ]]
}

@test "Plist::set, Plist::get, and Plist::delete support -- end-of-options marker for flag-like values" {
  run Plist::set "$PLIST_FILE" "dash_val" string -- "-q"
  [ "$status" -eq 0 ]

  run Plist::get "$PLIST_FILE" -- "dash_val"
  [ "$status" -eq 0 ]
  [ "$output" = "-q" ]

  run Plist::delete "$PLIST_FILE" -- "dash_val"
  [ "$status" -eq 0 ]
}

@test "Plist::keys lists root and nested dictionary keys via stdout or -a nameref" {
  Plist::set "$PLIST_FILE" "nested_dict" dict
  Plist::set "$PLIST_FILE" "nested_dict:alpha" string "1"
  Plist::set "$PLIST_FILE" "nested_dict:beta" integer "2"
  Plist::set "$PLIST_FILE" "nested_dict:sub" dict
  Plist::set "$PLIST_FILE" "nested_dict:sub:deep_key" string "ignored"
  Plist::set "$PLIST_FILE" "empty_dict" dict

  # Root dictionary keys via stdout
  run Plist::keys "$PLIST_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"AppName"* ]]
  [[ "$output" == *"nested_dict"* ]]
  [[ "$output" == *"empty_dict"* ]]

  # Nested dictionary keys (should not include deep_key from sub-dict)
  run Plist::keys "$PLIST_FILE" "nested_dict"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[0]}" = "alpha" ]
  [ "${lines[1]}" = "beta" ]
  [ "${lines[2]}" = "sub" ]

  # Empty dictionary returns 0 with empty output
  run Plist::keys "$PLIST_FILE" "empty_dict"
  [ "$status" -eq 0 ]
  [ -z "$output" ]

  # -a / --array nameref populates array and suppresses stdout
  local keys_arr=() stdout_capture=""
  stdout_capture=$(Plist::keys -a keys_arr "$PLIST_FILE" "nested_dict")
  [ -z "$stdout_capture" ]
  Plist::keys "$PLIST_FILE" "nested_dict" --array=keys_arr
  [ "${#keys_arr[@]}" -eq 3 ]
  [ "${keys_arr[0]}" = "alpha" ]
  [ "${keys_arr[1]}" = "beta" ]
  [ "${keys_arr[2]}" = "sub" ]
}

@test "Plist::keys returns appropriate E_PLIST_* codes on errors" {
  Plist::set "$PLIST_FILE" "some_arr" array

  run Plist::keys -q "$PLIST_FILE" "missing_dict"
  [ "$status" -eq "$E_PLIST_NOT_FOUND" ]
  [ -z "$output" ]

  run Plist::keys -q "$BATS_TEST_TMPDIR/missing.plist"
  [ "$status" -eq "$E_PLIST_NO_FILE" ]
  [ -z "$output" ]

  run Plist::keys -q "$PLIST_FILE" "AppName"
  [ "$status" -eq "$E_PLIST_TYPE_MISMATCH" ]
  [ -z "$output" ]

  run Plist::keys -q "$PLIST_FILE" "some_arr"
  [ "$status" -eq "$E_PLIST_TYPE_MISMATCH" ]
  [ -z "$output" ]

  run Plist::keys -q -a "l_reserved" "$PLIST_FILE"
  [ "$status" -eq "$E_PLIST_USAGE" ]
  [ -z "$output" ]
}

@test "Plist::* functions invoke sudo when --sudo is passed and sudo is available" {
  local sudo_log="$BATS_TEST_TMPDIR/sudo_calls.log"
  # shellcheck disable=SC2329
  sudo() {
    printf '%s\n' "$*" >> "$sudo_log"
    "$@"
  }
  export -f sudo

  run Plist::set --sudo "$PLIST_FILE" "sudo_key" string "sudo_val"
  [ "$status" -eq 0 ]
  [[ "$(< "$sudo_log")" == *"mkdir -p"* ]]
  [[ "$(< "$sudo_log")" == *"/usr/libexec/PlistBuddy -c Add :sudo_key string 'sudo_val' $PLIST_FILE"* ]]

  : > "$sudo_log"
  run Plist::get --sudo "$PLIST_FILE" "sudo_key"
  [ "$status" -eq 0 ]
  [ "$output" = "sudo_val" ]
  [[ "$(< "$sudo_log")" == *"test -f $PLIST_FILE"* ]]
  [[ "$(< "$sudo_log")" == *"/usr/libexec/PlistBuddy -c Print :sudo_key $PLIST_FILE"* ]]

  : > "$sudo_log"
  run Plist::keys --sudo "$PLIST_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"sudo_key"* ]]
  [[ "$(< "$sudo_log")" == *"/usr/libexec/PlistBuddy -x -c Print : $PLIST_FILE"* ]]

  : > "$sudo_log"
  run Plist::print --sudo "$PLIST_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"sudo_key = sudo_val"* ]]
  [[ "$(< "$sudo_log")" == *"/usr/libexec/PlistBuddy -c Print $PLIST_FILE"* ]]

  : > "$sudo_log"
  run Plist::dump --sudo --xml "$PLIST_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"<key>sudo_key</key>"* ]]
  [[ "$(< "$sudo_log")" == *"/usr/libexec/PlistBuddy -x -c Print $PLIST_FILE"* ]]

  : > "$sudo_log"
  run Plist::delete --sudo "$PLIST_FILE" "sudo_key"
  [ "$status" -eq 0 ]
  [[ "$(< "$sudo_log")" == *"/usr/libexec/PlistBuddy -c Delete :sudo_key $PLIST_FILE"* ]]

  unset -f sudo
}

@test "Plist::* functions gracefully ignore --sudo when sudo is not installed" {
  local __PLIST_NO_SUDO=1
  # shellcheck disable=SC2329
  sudo() {
    echo "ERROR: sudo should not have been called: $*" >&2
    return 99
  }
  export -f sudo

  run Plist::set --sudo "$PLIST_FILE" "no_sudo_key" string "works"
  [ "$status" -eq 0 ]

  run Plist::get --sudo "$PLIST_FILE" "no_sudo_key"
  [ "$status" -eq 0 ]
  [ "$output" = "works" ]

  run Plist::keys --sudo "$PLIST_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no_sudo_key"* ]]

  run Plist::print --sudo "$PLIST_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"no_sudo_key = works"* ]]

  run Plist::delete --sudo "$PLIST_FILE" "no_sudo_key"
  [ "$status" -eq 0 ]

  unset -f sudo
}
