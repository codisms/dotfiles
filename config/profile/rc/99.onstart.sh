# shellcheck shell=bash

if [[ -f "$HOME/.onstart" && $- == *i* ]]; then
  echo
  echo
  echo -e "\e[36m--[ .onstart ]-----------------------------------------------------------------------------------------------------------------------------\e[0m"
  if [[ -x "$HOME/.onstart" ]]; then
    "$HOME/.onstart"
  else
    CMD=$(cat "$HOME/.onstart")
    echo "Executing command: $CMD"
    eval "$CMD"
    unset CMD
  fi
  rm "$HOME/.onstart"
  echo -e "\e[36m-------------------------------------------------------------------------------------------------------------------------------------------\e[0m"
  echo
fi
