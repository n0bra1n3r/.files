. "$HOME/.cargo/env"

# .zshenv is read by every zsh (login or not, interactive or not), so this is
# where the shared definitions need to load.
[[ -f "$HOME/.profile" ]] && source "$HOME/.profile"
