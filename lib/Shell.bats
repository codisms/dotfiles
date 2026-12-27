#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

setup() {
  source "${BATS_TEST_DIRNAME}/Shell.sh"

  # Default mock process table: "PID|PPID|USER|TTY|COMM|ARGS"
  MOCK_PS_TABLE=()

  # shellcheck disable=SC2329
  ps() {
    local target_pid=""
    local list_all=0
    while [[ $# -gt 0 ]]; do
      case "$1" in
        -p)
          target_pid="$2"
          shift 2
          ;;
        -axo)
          list_all=1
          shift 2
          ;;
        *)
          shift
          ;;
      esac
    done

    local row pid ppid user tty comm args
    if ((list_all)); then
      for row in "${MOCK_PS_TABLE[@]}"; do
        IFS='|' read -r pid ppid user tty comm args <<< "$row"
        printf '%s %s %s %s %s %s\n' "$pid" "$ppid" "$user" "$tty" "$comm" "$args"
      done
      return 0
    fi

    for row in "${MOCK_PS_TABLE[@]}"; do
      IFS='|' read -r pid ppid user tty comm args <<< "$row"
      if [[ "$pid" == "$target_pid" ]]; then
        printf '%s %s %s %s\n' "$ppid" "$tty" "$comm" "$args"
        return 0
      fi
    done
    return 1
  }
}

@test "Shell::get_interactive skips non-interactive script shells to find parent login shell" {
  MOCK_PS_TABLE=(
    "$$|500|james|ttys001|/opt/homebrew/bin/bash|/opt/homebrew/bin/bash ./deploy.sh"
    "500|1|james|ttys001|-zsh|-zsh -l"
  )

  run Shell::get_interactive
  [ "$status" -eq 0 ]
  [ "$output" = "zsh" ]
}

@test "Shell::get_interactive skips shells invoked with -c or bundled -ic flags" {
  MOCK_PS_TABLE=(
    "$$|700|james|pts/0|bash|bash -ic 'echo hi'"
    "700|600|james|pts/0|sh|sh -c 'bash -ic ...'"
    "600|1|james|pts/0|/opt/homebrew/bin/nu|/opt/homebrew/bin/nu --config /tmp/cfg.nu"
  )

  run Shell::get_interactive
  [ "$status" -eq 0 ]
  [ "$output" = "nu" ]
}

@test "Shell::get_interactive returns 1 when detached from a terminal (? or ??)" {
  MOCK_PS_TABLE=(
    "$$|100|james|??|/bin/bash|/bin/bash /usr/local/bin/cron_job.sh"
    "100|1|james|??|/bin/zsh|/bin/zsh"
  )

  run Shell::get_interactive
  [ "$status" -eq 1 ]
  [ -z "$output" ]

  MOCK_PS_TABLE=(
    "$$|1|james|?|/bin/sh|/bin/sh"
  )

  run Shell::get_interactive
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "Shell::get_interactive does not expand glob characters in process arguments" {
  MOCK_PS_TABLE=(
    "$$|400|james|ttys002|bash|bash -c 'ls *'"
    "400|1|james|ttys002|fish|fish -i"
  )

  run Shell::get_interactive
  [ "$status" -eq 0 ]
  [ "$output" = "fish" ]
}

@test "Shell::get_parents annotates interactive, login, non-interactive, and non-shell processes" {
  MOCK_PS_TABLE=(
    "900|800|james|ttys001|/opt/homebrew/bin/bash|/opt/homebrew/bin/bash ./script.sh"
    "800|700|james|ttys001|zsh|zsh"
    "700|600|james|ttys001|-zsh|-zsh -l"
    "600|1|james|??|/Applications/iTerm.app/Contents/MacOS/iTerm2|/Applications/iTerm.app/Contents/MacOS/iTerm2"
    "1|0|root|??|/sbin/launchd|/sbin/launchd"
  )

  run Shell::get_parents 900
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = $'PID\tPPID\tUSER\tMODE\tARGS' ]
  [ "${lines[1]}" = $'900\t800\tjames\tnon-interactive\t/opt/homebrew/bin/bash ./script.sh' ]
  [ "${lines[2]}" = $'800\t700\tjames\tinteractive\tzsh' ]
  [ "${lines[3]}" = $'700\t600\tjames\tinteractive,login\t-zsh -l' ]
  [ "${lines[4]}" = $'600\t1\tjames\t-\t/Applications/iTerm.app/Contents/MacOS/iTerm2' ]
  [ "${lines[5]}" = $'1\t0\troot\t-\t/sbin/launchd' ]
}

@test "Shell::get_parents marks login-only detached shells and returns 1 for unknown PID" {
  MOCK_PS_TABLE=(
    "300|1|james|??|bash|bash -l -c 'echo cron'"
  )

  run Shell::get_parents 300
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = $'300\t1\tjames\tlogin\tbash -l -c \'echo cron\'' ]

  run Shell::get_parents 99999
  [ "$status" -eq 1 ]
}
