#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  PATH="${BATS_TEST_DIRNAME}:${PATH}"
  REMOTE_DIR="$BATS_TEST_TMPDIR/remote.git"
  REPO_DIR="$BATS_TEST_TMPDIR/repo"

  git init -q --bare -b main "$REMOTE_DIR"
  git clone -q "$REMOTE_DIR" "$REPO_DIR" 2> /dev/null
  cd "$REPO_DIR" || exit 1

  git config user.name "Test User"
  git config user.email "test@example.com"

  printf 'base\n' > README.md
  git add README.md
  git commit -q -m "initial commit"
  git push -q -u origin main

  # Create a merged feature branch, push it, then delete it on the remote
  git checkout -q -b feature/merged
  git push -q -u origin feature/merged
  git checkout -q main
  git push -q origin --delete feature/merged

  # Create an unmerged (squash-merged style) branch, push it, then delete it on the remote
  git checkout -q -b feature/unmerged
  printf 'unmerged work\n' > extra.txt
  git add extra.txt
  git commit -q -m "unmerged commit"
  git push -q -u origin feature/unmerged
  git checkout -q main
  git push -q origin --delete feature/unmerged
}

@test "git-orphan -h displays usage and exits 0" {
  run git-orphan -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: git orphan"* ]]
  [[ "$output" == *"--force"* ]]
  [[ "$output" == *"--no-fetch"* ]]
}

@test "git-orphan rejects --force in ls mode" {
  run --separate-stderr git-orphan ls --force
  [ "$status" -eq 1 ]
  [[ "$stderr" == *"only valid with 'git orphan rm' or 'git orphan prune'"* ]]
}

@test "git-orphan ls fetches with prune and lists gone branches" {
  run git-orphan ls
  [ "$status" -eq 0 ]
  [[ "$output" == *"STATE"* ]]
  [[ "$output" == *"BRANCH"* ]]
  [[ "$output" == *"feature/merged"* ]]
  [[ "$output" == *"feature/unmerged"* ]]
  [[ "$output" != *"main"* ]]
}

@test "git-orphan prune deletes merged gone branches and warns on unmerged ones without --force" {
  run --separate-stderr git-orphan prune
  [ "$status" -eq 0 ]
  [[ "$output" == *"Deleted branch feature/merged"* ]]
  [[ "$stderr" == *"Use 'git orphan rm --force'"* ]]

  # feature/merged should be gone, feature/unmerged should still exist
  run git branch --list feature/merged
  [ -z "$output" ]
  run git branch --list feature/unmerged
  [[ "$output" == *"feature/unmerged"* ]]
}

@test "git-orphan prune --force deletes unmerged gone branches" {
  run git-orphan prune --force
  [ "$status" -eq 0 ]
  [[ "$output" == *"Deleted branch feature/merged"* ]]
  [[ "$output" == *"Deleted branch feature/unmerged"* ]]

  run git-orphan ls --no-fetch
  [ "$status" -eq 0 ]
  [[ "$output" == *"No orphaned local branches found."* ]]
}

@test "git-orphan prune skips an orphaned branch if it is currently checked out" {
  git fetch -q --prune
  git checkout -q feature/merged

  run --separate-stderr git-orphan prune --no-fetch
  [ "$status" -eq 0 ]
  [[ "$stderr" == *"Skipping 'feature/merged' (currently checked out)"* ]]
}
