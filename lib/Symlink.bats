#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/Symlink.sh"
  export COLOR_MODE="off"

  SRC_DIR="$BATS_TEST_TMPDIR/src"
  DEST_DIR="$BATS_TEST_TMPDIR/dest"
  mkdir -p "$SRC_DIR" "$DEST_DIR"

  SRC_FILE="$SRC_DIR/config.txt"
  printf 'hello' > "$SRC_FILE"
  chmod 644 "$SRC_FILE"
}

get_mode() {
  stat -c '%a' "$1" 2> /dev/null || stat -f '%Lp' "$1"
}

@test "Symlink::create creates symlink, parent directories, and enforces restrictive permissions" {
  local target="$DEST_DIR/nested/sub/config.txt"

  run Symlink::create "$SRC_FILE" "$target"
  [ "$status" -eq 0 ]
  [ -L "$target" ]
  [ "$(readlink -f "$target")" = "$(readlink -f "$SRC_FILE")" ]

  # Verify group/other permissions were stripped (mode 600)
  local mode
  mode=$(get_mode "$SRC_FILE")
  [ "$mode" = "600" ]
}

@test "Symlink::create enforces 700 directory permissions when linking a directory" {
  local src_sub="$SRC_DIR/dir"
  mkdir -p "$src_sub"
  printf 'inner' > "$src_sub/item.txt"
  chmod 755 "$src_sub"
  chmod 644 "$src_sub/item.txt"

  local target="$DEST_DIR/dir_link"
  Symlink::create -q "$src_sub" "$target"

  [ -L "$target" ]
  [ "$(get_mode "$src_sub")" = "700" ]
  [ "$(get_mode "$src_sub/item.txt")" = "600" ]
}

@test "Symlink::create is idempotent when symlink already points to source" {
  local target="$DEST_DIR/config.txt"
  ln -sn "$SRC_FILE" "$target"

  run Symlink::create "$SRC_FILE" "$target"
  [ "$status" -eq 0 ]
  [[ "$output" == *"already exists; skipping"* ]]
  [ ! -e "${target}.orig" ]
}

@test "Symlink::create backs up existing destination to .orig and fails with E_SYMLINK_BACKUP_EXISTS on collision" {
  local target="$DEST_DIR/config.txt"
  printf 'original_content' > "$target"

  run Symlink::create "$SRC_FILE" "$target"
  [ "$status" -eq 0 ]
  [ -L "$target" ]
  [ -f "${target}.orig" ]
  [ "$(< "${target}.orig")" = "original_content" ]

  # Replace symlink with a new file while .orig still exists -> must fail
  rm "$target"
  printf 'newer_content' > "$target"

  run Symlink::create "$SRC_FILE" "$target"
  [ "$status" -eq "$E_SYMLINK_BACKUP_EXISTS" ]
  [[ "$output" == *"already exists; returning"* ]]
  [ "$(< "$target")" = "newer_content" ]
}

@test "Symlink::create deletes existing destination without backup when --no-backup is passed" {
  local target="$DEST_DIR/config.txt"
  printf 'disposable' > "$target"

  run Symlink::create --no-backup "$SRC_FILE" "$target"
  [ "$status" -eq 0 ]
  [ -L "$target" ]
  [ ! -e "${target}.orig" ]
}

@test "Symlink::create replaces broken symlinks cleanly without creating .orig" {
  local target="$DEST_DIR/broken_link"
  ln -sn "$SRC_DIR/does_not_exist" "$target"

  run Symlink::create "$SRC_FILE" "$target"
  [ "$status" -eq 0 ]
  [ -L "$target" ]
  [ "$(readlink -f "$target")" = "$(readlink -f "$SRC_FILE")" ]
  [ ! -e "${target}.orig" ]
}

@test "Symlink::create does nothing when --skip-if-exists is passed and target exists" {
  local target="$DEST_DIR/existing.txt"
  printf 'keep_me' > "$target"

  run Symlink::create --skip-if-exists "$SRC_FILE" "$target"
  [ "$status" -eq 0 ]
  [ ! -L "$target" ]
  [ "$(< "$target")" = "keep_me" ]
}

@test "Symlink::create records uninstall steps when UninstallGenerator is initialized" {
  local uninstall_script="$BATS_TEST_TMPDIR/uninstall.sh"
  local target="$DEST_DIR/tracked.txt"

  UninstallGenerator::init -q --filename "$uninstall_script"
  Symlink::create -q "$SRC_FILE" "$target"
  UninstallGenerator::close

  grep -Fq "delete_and_restore_orig \"$target\"" "$uninstall_script"
}

@test "Symlink::create returns E_SYMLINK_USAGE and E_SYMLINK_NO_SOURCE on invalid inputs" {
  run Symlink::create
  [ "$status" -eq "$E_SYMLINK_USAGE" ]

  run Symlink::create "$SRC_FILE"
  [ "$status" -eq "$E_SYMLINK_USAGE" ]

  run Symlink::create --unknown-flag "$SRC_FILE" "$DEST_DIR/out"
  [ "$status" -eq "$E_SYMLINK_USAGE" ]

  run Symlink::create "$SRC_DIR/missing.txt" "$DEST_DIR/out"
  [ "$status" -eq "$E_SYMLINK_NO_SOURCE" ]
}
