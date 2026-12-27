#!/usr/bin/env bats

setup() {
  PATH="${BATS_TEST_DIRNAME}:${PATH}"
  WORK_DIR="$BATS_TEST_TMPDIR/workspace"
  mkdir -p "$WORK_DIR/repo-a" "$WORK_DIR/nested/repo-b" "$WORK_DIR/local-only" "$WORK_DIR/.hidden-repo"
  cd "$WORK_DIR" || exit 1

  # Set up a bare remote for repo-a and nested/repo-b
  git init -q --bare "$BATS_TEST_TMPDIR/remote.git"

  for r in "$WORK_DIR/repo-a" "$WORK_DIR/nested/repo-b"; do
    git -C "$r" init -q -b main
    git -C "$r" config user.name "Test User"
    git -C "$r" config user.email "test@example.com"
    printf 'hello\n' > "$r/README.md"
    git -C "$r" add .
    git -C "$r" commit -q -m "initial"
    git -C "$r" remote add origin "$BATS_TEST_TMPDIR/remote.git"
  done

  # Set up a repository with no remote configured
  git -C "$WORK_DIR/local-only" init -q -b main
  git -C "$WORK_DIR/local-only" config user.name "Test User"
  git -C "$WORK_DIR/local-only" config user.email "test@example.com"
  printf 'local\n' > "$WORK_DIR/local-only/README.md"
  git -C "$WORK_DIR/local-only" add .
  git -C "$WORK_DIR/local-only" commit -q -m "local commit"

  # Set up a hidden directory repo that should be excluded by default
  git -C "$WORK_DIR/.hidden-repo" init -q -b main
}

@test "git-all -h displays usage and exits 0" {
  run git-all -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: git all"* ]]
  [[ "$output" == *"--recurse"* ]]
}

@test "git-all fails when no git subcommand is provided" {
  run git-all
  [ "$status" -eq 1 ]
  [[ "$output" == *"Missing Git subcommand"* ]]
}

@test "git-all searches only immediate child repositories by default and skips hidden dirs" {
  run git-all status -s
  [ "$status" -eq 0 ]
  [[ "$output" == *"repo-a"* ]]
  [[ "$output" == *"local-only"* ]]
  [[ "$output" != *"nested/repo-b"* ]]
  [[ "$output" != *".hidden-repo"* ]]
}

@test "git-all -r searches nested repositories recursively" {
  run git-all -r status -s
  [ "$status" -eq 0 ]
  [[ "$output" == *"repo-a"* ]]
  [[ "$output" == *"local-only"* ]]
  [[ "$output" == *"nested/repo-b"* ]]
  [[ "$output" != *".hidden-repo"* ]]
}

@test "git-all skips repos without remotes on network commands like fetch" {
  run git-all fetch
  [ "$status" -eq 0 ]
  [[ "$output" == *"repo-a"* ]]
  [[ "$output" == *"No remote configured"* ]]
}

@test "git-all forwards flags after the subcommand to git without collision" {
  run git-all -r branch -r
  [ "$status" -eq 0 ]
  [[ "$output" == *"repo-a"* ]]
  [[ "$output" == *"nested/repo-b"* ]]
}
