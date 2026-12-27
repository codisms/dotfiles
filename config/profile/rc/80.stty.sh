# shellcheck shell=bash

# Disables terminal flow control (Ctrl+S and Ctrl+Q)
[[ $- == *i* ]] && stty -ixon
