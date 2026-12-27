# shellcheck shell=bash

export EDITOR=vim

[[ ":$PATH:" != *":node_modules/.bin:"* ]] && export PATH=$PATH:node_modules/.bin

# Set colors when using less for view man pages
export LESS_TERMCAP_mb=$'\e[01;31m'
export LESS_TERMCAP_md=$'\e[01;31m'
export LESS_TERMCAP_me=$'\e[0m'
export LESS_TERMCAP_se=$'\e[0m'
export LESS_TERMCAP_so=$'\e[01;44;33m'
export LESS_TERMCAP_ue=$'\e[0m'
export LESS_TERMCAP_us=$'\e[01;32m'

if command -v bat > /dev/null 2>&1; then
  export MANPAGER="bat -plman"
elif command -v batcat > /dev/null 2>&1; then
  export MANPAGER="batcat -plman"
fi

export INPUTRC="$XDG_CONFIG_HOME/readline/inputrc"
export AWS_CONFIG_FILE="$XDG_CONFIG_HOME/aws/config"
export AWS_SHARED_CREDENTIALS_FILE="$XDG_CONFIG_HOME/aws/credentials"
export NODE_REPL_HISTORY="$XDG_STATE_HOME/node_repl_history"
export NPM_CONFIG_USERCONFIG="$XDG_CONFIG_HOME/npm/npmrc"
export NPM_CONFIG_CACHE="$XDG_CACHE_HOME/npm"
export COPILOT_HOME="$XDG_CONFIG_HOME/copilot"
export COPILOT_CACHE_HOME="$XDG_CACHE_HOME/copilot"

export CARGO_HOME="$XDG_DATA_HOME/cargo"
[[ ":$PATH:" != *":$CARGO_HOME/bin:"* ]] && export PATH="$PATH:$CARGO_HOME/bin"
