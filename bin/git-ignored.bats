#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  PATH="${BATS_TEST_DIRNAME}:${PATH}"
  REPO_DIR="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$REPO_DIR/src"
  cd "$REPO_DIR" || exit 1

  git init -q -b main
  git config user.name "Test User"
  git config user.email "test@example.com"
  git config core.excludesFile /dev/null

  printf '*.log\nbuild/\n' > .gitignore
  printf 'keep\n' > tracked.txt
  git add .gitignore tracked.txt
  git commit -q -m "initial commit"
}

@test "git-ignored fails outside a git working tree" {
  cd "$BATS_TEST_TMPDIR" || exit 1
  run --separate-stderr git-ignored
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"Not inside a Git working tree"* ]]
}

@test "git-ignored -h displays usage and exits 0" {
  run git-ignored -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: git ignored"* ]]
}

@test "git-ignored reports when no ignored files exist" {
  run git-ignored
  [ "$status" -eq 0 ]
  [[ "$output" == *"No ignored files found."* ]]
}

@test "git-ignored lists ignored files with source, line number, and pattern" {
  printf 'debug\n' > app.log
  mkdir -p build
  printf 'bin\n' > build/output.o
  printf 'nested\n' > src/trace.log

  run git-ignored
  [ "$status" -eq 0 ]
  [[ "$output" == *"SOURCE"* ]]
  [[ "$output" == *"LINE"* ]]
  [[ "$output" == *"PATTERN"* ]]
  [[ "$output" == *"FILE"* ]]
  [[ "$output" == *".gitignore"* ]]
  [[ "$output" == *"*.log"* ]]
  [[ "$output" == *"app.log"* ]]
  [[ "$output" == *"build/"* ]]
  [[ "$output" == *"src/trace.log"* ]]
}

@test "git-ignored filters by pathspec when provided" {
  printf 'debug\n' > app.log
  printf 'nested\n' > src/trace.log

  run git-ignored src/
  [ "$status" -eq 0 ]
  [[ "$output" == *"src/trace.log"* ]]
  [[ "$output" != *"app.log"* ]]
}
