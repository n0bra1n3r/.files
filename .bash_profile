#!/usr/bin/env bash

# Every login shell gets the shared definitions (PATH, functions, aliases).
source "$HOME/.profile"

# Interactive login shells also get the interactive bash setup.
if [[ $- == *i* ]] && [[ -f "$HOME/.bashrc" ]]; then
  source "$HOME/.bashrc"
fi
