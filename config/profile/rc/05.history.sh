# shellcheck shell=bash
# shellcheck disable=SC2034

HISTORY_SIZE=10000
SHARE_HISTORY_ACROSS_SESSIONS=0

######################################################################################################################
# Set up zsh history

if [[ -n "$ZSH_VERSION" ]]; then
  HISTFILE="$XDG_STATE_HOME/zsh/history"
  [[ -d "$XDG_STATE_HOME/zsh" ]] || mkdir -p "$XDG_STATE_HOME/zsh"
  if [[ -f "$HOME/.zsh_history" ]]; then
    [[ -f "$HISTFILE" ]] && cp -p "$HISTFILE" "${HISTFILE}.bak"
    mv "$HOME/.zsh_history" "$HISTFILE"
  fi

  HISTSIZE=$HISTORY_SIZE
  SAVEHIST=$HISTORY_SIZE

  setopt EXTENDED_HISTORY       # Record timestamp and duration
  setopt HIST_EXPIRE_DUPS_FIRST # Delete duplicates first when file exceeds limit
  setopt HIST_IGNORE_DUPS       # Ignore consecutive duplicate commands
  setopt HIST_IGNORE_ALL_DUPS   # Delete old duplicate entry when a new one is added
  setopt HIST_IGNORE_SPACE      # Ignore commands starting with a space
  setopt HIST_SAVE_NO_DUPS      # Do not write duplicate entries to the file
  setopt HIST_REDUCE_BLANKS     # Remove extra spaces
  setopt HIST_VERIFY            # Preview history expansions before executing
  unsetopt INC_APPEND_HISTORY   # Do not write immediately after every command

  if ((SHARE_HISTORY_ACROSS_SESSIONS)); then
    setopt SHARE_HISTORY # Share history across all open terminal sessions
  else
    # Save on exit only (isolated panes)
    setopt APPEND_HISTORY  # Append to history file on exit instead of overwriting
    unsetopt SHARE_HISTORY # Do not live-sync across active panes
  fi

  HISTORY_IGNORE="(ls|ll|la|cd|cd *|pwd|clear|exit|history)"

######################################################################################################################
# Set up bash history

elif [[ -n "$BASH_VERSION" ]]; then
  HISTFILE="$XDG_STATE_HOME/bash/history"
  [[ -d "$XDG_STATE_HOME/bash" ]] || mkdir -p "$XDG_STATE_HOME/bash"
  if [[ -f "$HOME/.bash_history" ]]; then
    [[ -f "$HISTFILE" ]] && cp -p "$HISTFILE" "${HISTFILE}.bak"
    mv "$HOME/.bash_history" "$HISTFILE"
  fi

  HISTSIZE=$HISTORY_SIZE
  HISTFILESIZE=$HISTORY_SIZE

  # Record timestamps in YYYY-MM-DD HH:MM:SS format
  HISTTIMEFORMAT="%F %T "

  # Ignore consecutive duplicates and commands starting with a space
  HISTCONTROL=ignorespace:ignoredups:erasedups

  # Append to the history file instead of overwriting it on exit
  shopt -s histappend

  # Save multi-line commands as one single entry
  shopt -s cmdhist

  if ((SHARE_HISTORY_ACROSS_SESSIONS)); then
    # Immediately write and reload history across open terminals after every command
    PROMPT_COMMAND="history -a; history -n${PROMPT_COMMAND:+; $PROMPT_COMMAND}"
  fi

  HISTIGNORE="ls:ll:la:cd:cd *:pwd:clear:exit:history"
fi

unset HISTORY_SIZE SHARE_HISTORY_ACROSS_SESSIONS
