#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  SCRIPT="${BATS_TEST_DIRNAME}/git-history"
  export COLOR_MODE="off"

  REPO_DIR="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$REPO_DIR"
  cd "$REPO_DIR" || true

  git init -q -b main
  git config user.name "Test User"
  git config user.email "test@example.com"

  # Commit 1: active tracked file + file that will be deleted later
  mkdir -p src config
  printf 'keep-me\n' > src/app.sh
  printf 'SECRET_KEY=supersecret\n' > config/secrets.env
  printf 'temporary-blob-data\n' > old-dump.sql
  git add .
  git commit -q -m "Initial commit"

  # Commit 2: delete old-dump.sql, modify active files
  git rm -q old-dump.sql
  printf 'SECRET_KEY=updatedsecret\n' > config/secrets.env
  printf 'keep-me-v2\n' > src/app.sh
  git add -A
  git commit -q -m "Remove old dump and update secrets"
}

@test "git-history ls summarizes repository objects, depth, --deleted-only, and single-file revisions" {
  run "$SCRIPT" ls --output tsv
  [ "$status" -eq 0 ]
  [[ "$output" == *"config/secrets.env"* ]]
  [[ "$output" == *"old-dump.sql"* ]]
  [[ "$output" == *"src/app.sh"* ]]

  run "$SCRIPT" ls --deleted-only --output tsv
  [ "$status" -eq 0 ]
  [[ "$output" == *"old-dump.sql"* ]]
  [[ "$output" != *"src/app.sh"* ]]

  # Single-file revision history (1 header row + 2 revisions = 3 lines)
  run "$SCRIPT" ls config/secrets.env --output tsv
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -eq 3 ]
}

@test "git-history rm purges active file from history while leaving it as an untracked working-tree file" {
  if ! command -v git-filter-repo > /dev/null 2>&1; then
    skip "git-filter-repo not installed"
  fi

  run "$SCRIPT" rm --yes --no-backup config/secrets.env
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Retained as untracked"* ]]
  [[ "$output" == *"config/secrets.env"* ]]

  # Active file still exists on disk with its latest contents
  [ -f "$REPO_DIR/config/secrets.env" ]
  [ "$(< "$REPO_DIR/config/secrets.env")" = "SECRET_KEY=updatedsecret" ]

  # File is untracked in git status and completely absent from git log
  [[ "$(git status --porcelain --untracked-files=all)" == *"?? config/secrets.env"* ]]
  [ -z "$(git log --all --oneline -- config/secrets.env)" ]
}

@test "git-history rm purges already-deleted file without recreating it in working tree" {
  if ! command -v git-filter-repo > /dev/null 2>&1; then
    skip "git-filter-repo not installed"
  fi

  run "$SCRIPT" rm --yes --no-backup old-dump.sql
  echo "$output"
  [ "$status" -eq 0 ]
  [[ "$output" != *"Retained as untracked"* ]]
  [ ! -e "$REPO_DIR/old-dump.sql" ]
  [ -z "$(git log --all --oneline -- old-dump.sql)" ]
}

@test "git-history show outputs the last version of a deleted file before deletion" {
  run --separate-stderr "$SCRIPT" show --raw old-dump.sql
  [ "$status" -eq 0 ]
  [ "$output" = "temporary-blob-data" ]
  [[ "$stderr" == *"before deletion"* ]]
}
