# shellcheck shell=bash

# set iTerm2 title
[[ $- == *i* ]] && printf '\033]0;%s\007' "${HOST:-$HOSTNAME}"
