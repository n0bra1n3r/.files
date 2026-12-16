# Shared definitions (PATH, secret, run, aliases) come from ~/.profile via
# ~/.zshenv, for login and non-login shells alike.

if [[ -f "/usr/share/cachyos-zsh-config/cachyos-config.zsh" ]]; then
    source /usr/share/cachyos-zsh-config/cachyos-config.zsh
fi

eval "$(starship init zsh)"
