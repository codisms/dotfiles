#!/usr/bin/env bats
# shellcheck disable=SC2016

bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/UninstallGenerator.sh"
  OUT_SCRIPT="$BATS_TEST_TMPDIR/nested/uninstall.sh"
}

@test "UninstallGenerator::init creates script with helpers, preamble, and --filename=path support" {
  local out_log="$BATS_TEST_TMPDIR/init.out"
  UninstallGenerator::init --filename="$OUT_SCRIPT" "CUSTOM_PREAMBLE=1" > "$out_log"

  [[ "$(< "$out_log")" == *"Writing uninstall file to $OUT_SCRIPT"* ]]
  [ -f "$OUT_SCRIPT" ]

  grep -q "^#!/usr/bin/env bash" "$OUT_SCRIPT"
  grep -q "^deep_rm()" "$OUT_SCRIPT"
  grep -q "^delete_and_restore_orig()" "$OUT_SCRIPT"
  grep -q "^CUSTOM_PREAMBLE=1$" "$OUT_SCRIPT"

  UninstallGenerator::close
}

@test "UninstallGenerator::init returns E_UNINSTALL_USAGE for bad flags or missing filename" {
  run UninstallGenerator::init --unknown-flag
  [ "$status" -eq "$E_UNINSTALL_USAGE" ]

  run UninstallGenerator::init --filename
  [ "$status" -eq "$E_UNINSTALL_USAGE" ]

  run UninstallGenerator::init -q --filename --next-flag
  [ "$status" -eq "$E_UNINSTALL_USAGE" ]
  [ -z "$output" ]
}

@test "UninstallGenerator writes steps in LIFO order, makes script executable, and resets state on close" {
  UninstallGenerator::init -q --filename "$OUT_SCRIPT"
  UninstallGenerator::add_step "echo step_1"
  UninstallGenerator::add_step "echo step_2"
  UninstallGenerator::write_steps "Section One"
  UninstallGenerator::add_step "echo step_3"
  UninstallGenerator::close "All Cleaned Up"

  [ -x "$OUT_SCRIPT" ]
  [ -z "$_UNINSTALL_GEN_FILENAME" ]
  [ "$_UNINSTALL_GEN_HAS_STEPS" -eq 0 ]

  # Verify LIFO order within Section One (step_2 before step_1) and footer message
  local content
  content=$(< "$OUT_SCRIPT")
  [[ "$content" == *'echoc :header: "Section One"'*$'\n'"echo step_2"$'\n'"echo step_1"* ]]
  [[ "$content" == *"echo step_3"* ]]
  [[ "$content" == *'echo "All Cleaned Up"'* ]]
}

@test "UninstallGenerator::close removes empty uninstall script when no steps were added" {
  UninstallGenerator::init -q --filename "$OUT_SCRIPT"
  [ -f "$OUT_SCRIPT" ]

  UninstallGenerator::close
  [ ! -f "$OUT_SCRIPT" ]
}

@test "UninstallGenerator auto-closes via EXIT trap in subshell" {
  run "$BASH" -c '
    source "$1"
    UninstallGenerator::init -q --filename "$2"
    UninstallGenerator::add_step "echo auto_flushed_step"
  ' _ "${BATS_TEST_DIRNAME}/UninstallGenerator.sh" "$OUT_SCRIPT"

  [ "$status" -eq 0 ]
  [ -x "$OUT_SCRIPT" ]
  grep -q "echo auto_flushed_step" "$OUT_SCRIPT"
}

@test "UninstallGenerator functions no-op safely when called before init" {
  run UninstallGenerator::add_step "echo ignored"
  [ "$status" -eq 0 ]

  run UninstallGenerator::write_steps "Ignored Header"
  [ "$status" -eq 0 ]

  run UninstallGenerator::close
  [ "$status" -eq 0 ]
}

@test "UninstallGenerator::init generated deep_rm and delete_and_restore_orig clean up files, .DS_Store, empty dirs, and .orig backups" {
  UninstallGenerator::init -q --filename "$OUT_SCRIPT"
  UninstallGenerator::add_step "echo ok"
  UninstallGenerator::close

  run "$BASH" -c '
    export HOME="$1/fake_home"
    mkdir -p "$HOME/app/sub/empty"
    touch "$HOME/app/sub/empty/.DS_Store"
    printf "new_cfg" > "$HOME/app/sub/config.conf"
    printf "old_cfg" > "$HOME/app/sub/config.conf.orig"

    sed -n "/^deep_rm()/,/^}/p; /^delete_and_restore_orig()/,/^}/p" "$2" > "$1/helpers.sh"
    source "$1/helpers.sh"

    delete_and_restore_orig "$HOME/app/sub/config.conf"
    [ "$(< "$HOME/app/sub/config.conf")" = "old_cfg" ]
    [ ! -e "$HOME/app/sub/config.conf.orig" ]

    deep_rm "$HOME/app/sub/config.conf"
    [ ! -e "$HOME/app/sub/config.conf" ]
    [ ! -d "$HOME/app/sub" ]
    [ ! -d "$HOME/app" ]
    [ -d "$HOME" ]
  ' _ "$BATS_TEST_TMPDIR" "$OUT_SCRIPT"

  [ "$status" -eq 0 ]
}

@test "UninstallGenerator::init generated deep_rm and delete_and_restore_orig handle symlinks, non-empty dirs, and edge cases" {
  UninstallGenerator::init -q --filename "$OUT_SCRIPT"
  UninstallGenerator::add_step "echo ok"
  UninstallGenerator::close

  run "$BASH" -c '
    export HOME="$1/fake_home"
    mkdir -p "$HOME/keep_dir/nested"
    printf "sibling" > "$HOME/keep_dir/keep.txt"
    printf "target" > "$HOME/keep_dir/nested/item.txt"
    ln -s "$HOME/does_not_exist" "$HOME/keep_dir/broken_link"
    printf "only_backup" > "$HOME/keep_dir/restored_only.txt.orig"

    sed -n "/^deep_rm()/,/^}/p; /^delete_and_restore_orig()/,/^}/p" "$2" > "$1/helpers.sh"
    source "$1/helpers.sh"

    # Empty argument fails; missing target succeeds
    ! deep_rm ""
    deep_rm "$HOME/nonexistent_path"

    # Removes broken symlink
    deep_rm "$HOME/keep_dir/broken_link"
    [ ! -L "$HOME/keep_dir/broken_link" ]

    # Deletes nested dir but stops at keep_dir because keep.txt exists
    deep_rm "$HOME/keep_dir/nested/item.txt"
    [ ! -d "$HOME/keep_dir/nested" ]
    [ -f "$HOME/keep_dir/keep.txt" ]

    # Restores .orig even when active target does not exist
    delete_and_restore_orig "$HOME/keep_dir/restored_only.txt"
    [ "$(< "$HOME/keep_dir/restored_only.txt")" = "only_backup" ]
    [ ! -e "$HOME/keep_dir/restored_only.txt.orig" ]
  ' _ "$BATS_TEST_TMPDIR" "$OUT_SCRIPT"

  [ "$status" -eq 0 ]
}

@test "UninstallGenerator::rename moves file or directory and queues restoration" {
  local src_file="$BATS_TEST_TMPDIR/settings.json"
  local dst_file="$BATS_TEST_TMPDIR/settings.json.bak"
  printf "original_data" > "$src_file"

  UninstallGenerator::init -q --filename "$OUT_SCRIPT"
  UninstallGenerator::rename "$src_file" "$dst_file"
  UninstallGenerator::close

  [ ! -e "$src_file" ]
  [ -f "$dst_file" ]
  grep -q "restore_renamed" "$OUT_SCRIPT"

  # Simulate installer creating a replacement file at the original path
  printf "new_data" > "$src_file"

  # Extract and run the generated restoration step
  run "$BASH" -c '
    export HOME="$1"
    sed -n "/^deep_rm()/,/^}/p; /^restore_renamed()/,/^}/p; /^restore_renamed /p" "$2" > "$1/run_restore.sh"
    source "$1/run_restore.sh"
  ' _ "$BATS_TEST_TMPDIR" "$OUT_SCRIPT"

  [ "$status" -eq 0 ]
  [ ! -e "$dst_file" ]
  [ "$(< "$src_file")" = "original_data" ]
}

@test "UninstallGenerator::rename queues cleanup step even when source does not exist" {
  local missing_src="$BATS_TEST_TMPDIR/nonexistent.conf"
  local dst_backup="$BATS_TEST_TMPDIR/nonexistent.conf.bak"

  UninstallGenerator::init -q --filename "$OUT_SCRIPT"
  UninstallGenerator::rename "$missing_src" "$dst_backup"
  UninstallGenerator::close

  [ -x "$OUT_SCRIPT" ]
  [ ! -e "$dst_backup" ]
  grep -q "restore_renamed" "$OUT_SCRIPT"

  # Simulate installer creating a file at the target path after rename was called
  printf "installed_data" > "$missing_src"

  # Running the generated restore step should clean up the newly installed path
  run "$BASH" -c '
    export HOME="$1"
    sed -n "/^deep_rm()/,/^}/p; /^restore_renamed()/,/^}/p; /^restore_renamed /p" "$2" > "$1/run_restore.sh"
    source "$1/run_restore.sh"
  ' _ "$BATS_TEST_TMPDIR" "$OUT_SCRIPT"

  [ "$status" -eq 0 ]
  [ ! -e "$missing_src" ]
  [ ! -e "$dst_backup" ]
}
