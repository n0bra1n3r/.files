# Shared entry point for bash and zsh. Several startup files may source this
# in the same shell process, so load it only once.
if [[ -n ${PROFILE_LOADED-} ]]; then
  return 0
fi
PROFILE_LOADED=1

# Add tool directories without appending duplicates in nested shells.
case ":$PATH:" in
  *":$HOME/.nimble/bin:"*) ;;
  *) PATH="$PATH:$HOME/.nimble/bin" ;;
esac
case ":$PATH:" in
  *":$HOME/.local/bin:"*) ;;
  *) PATH="$PATH:$HOME/.local/bin" ;;
esac

SANDBOX="$HOME/Sandbox"

export PATH
export SANDBOX

# Non-interactive bash reads only $BASH_ENV, not .bash_profile/.bashrc, so
# point it here to give bare `bash -c` shells the same functions (run, ...).
# Skipped on Windows, where this file runs vcvarsall.sh.
if [[ "${OS-}" != Windows* && -z "${BASH_ENV-}" ]]; then
  export BASH_ENV="$HOME/.profile"
fi

if [[ "$OS" == "Windows"* ]]; then
  vs_init="$HOME/.vs_init"
  if [ ! -f "$vs_init" ]; then
    vs_id=$(winget list --name "Visual Studio" --source winget | grep -oE "Microsoft\.VisualStudio\.[0-9]{4}\.[a-zA-Z]+")
    if [ -z "$vs_id" ]; then
      vs_id="Microsoft.VisualStudio.2022.Community"
    fi
    if winget list --id "$vs_id" &>/dev/null; then
      edition=$(echo "$vs_id" | awk -F. '{print $NF}')
      "/c/Program Files (x86)/Microsoft Visual Studio/Installer/vs_installer.exe" modify \
        --installPath "C:\\Program Files\\Microsoft Visual Studio\\2022\\$edition" \
        --passive --norestart \
        --add "Microsoft.VisualStudio.Component.VC.Tools.x86.x64" \
        --add "Microsoft.VisualStudio.Component.Windows11SDK.22000"
    else
      winget install "$vs_id" \
      --silent --override "--passive --norestart --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.Windows11SDK.22000"
    fi
    touch "$vs_init"
  fi
  eval "$(vcvarsall.sh x64)"
fi

secret() {
  local var_name="$1"
  local secrets_file="$HOME/.config/secrets"
  if [[ -z "$var_name" ]]; then
    echo "Usage: secret <environment_variable_name>" >&2
    return 1
  fi
  local current_value
  eval "current_value=\$$var_name"
  if [[ -n "$current_value" ]]; then
    return 0
  fi
  if [[ -f "$secrets_file" ]]; then
    source "$secrets_file"
    eval "current_value=\$$var_name"
    if [[ -n "$current_value" ]]; then
      return 0
    fi
  fi
  local var_value
  if [[ -n "$ZSH_VERSION" ]]; then
    echo -n "Enter the value for $var_name: "
    read -s var_value
    echo
  else
    read -s -p "Enter the value for $var_name: " var_value
    echo
  fi
  mkdir -p "$(dirname "$secrets_file")"
  echo "export $var_name=\"$var_value\"" >> "$secrets_file"
  eval "export $var_name=\"$var_value\""
}

git() {
  command git \
    -c include.path="$HOME/.config/git/config" \
    -c url."https://$GH_USER:$GH_TOKEN@github.com".insteadOf="https://github.com" \
    "$@"
}

ante() {
  if ! command -v ante &> /dev/null; then
    curl -fsSL https://ante.run/install.sh && mkdir -p "$SANDBOX"
  fi
  ("$HOME/.ante/bin/ante" "$@")
}

basalt() {
  if ! command -v ante &> /dev/null; then
    curl -fsSL https://ante.run/install.sh && mkdir -p "$SANDBOX"
  fi
  ("$HOME/.ante/bin/ante" --provider basalt --model qwen4 "$@")
}

strata() {
  if ! command -v ante &> /dev/null; then
    curl -fsSL https://ante.run/install.sh && mkdir -p "$SANDBOX"
  fi
  ("$HOME/.ante/bin/ante" --provider strata --model qwen4 "$@")
}

# Run a command in the macOS Aqua session. SSH shells live in the Background
# launchd session, so start a Terminal-hosted screen session if needed.
# Output streams back until the command exits; use -d to detach instead.
run() {
  local detach=0
  if [[ $1 == -d || $1 == --detach ]]; then
    detach=1
    shift
  fi
  if [[ $1 == -- ]]; then
    shift
  fi
  if (( $# == 0 )); then
    echo "usage: run [-d|--detach] <command> [args...]" >&2
    return 2
  fi

  # Non-macOS has no Aqua session: run the command directly, with no screen,
  # Terminal, or launchd logic.
  if [[ "$(uname -s)" != Darwin ]]; then
    "$@"
    return
  fi

  # Already in an Aqua context (local GUI terminal or the screen session).
  if [[ "$(launchctl managername 2>/dev/null)" == Aqua ]]; then
    "$@"
    return
  fi

  local session="${RUN_SESSION:-command-runner}"
  local workdir="$PWD"

  if ! screen -ls 2>/dev/null | grep -q "[.]${session}[[:space:]]"; then
    # Launch a hidden applet. LaunchServices starts it in Aqua, and its shell
    # starts screen detached, so no Terminal window is needed.
    if [[ "$session" == *[!A-Za-z0-9_.-]* ]]; then
      echo "run: invalid session name '$session'" >&2
      return 1
    fi
    local appdir="$HOME/Library/Application Support/command-runner"
    local app="$appdir/${session}.app"
    local script i
    script="do shell script \"/usr/bin/screen -ls 2>/dev/null | /usr/bin/grep -q '[.]${session}[[:space:]]' || /usr/bin/screen -dmS ${session} /bin/zsh -l; exit 0\""
    /bin/mkdir -p "$appdir" || return 1
    # Keep the applet stable: rebuilding it changes its ad-hoc cdhash, which
    # invalidates any Screen Recording grant in System Settings.
    if [[ ! -x "$app/Contents/MacOS/applet" || -n "${RUN_REBUILD_APPLET:-}" ]]; then
      /bin/rm -rf "$app"
      /usr/bin/osacompile -o "$app" -e "$script" >/dev/null 2>&1 || {
        echo "run: failed to create screen launcher" >&2
        return 1
      }
    fi
    /usr/bin/open -gj "$app" || {
      echo "run: failed to launch screen runner" >&2
      return 1
    }

    for i in {1..100}; do
      screen -ls 2>/dev/null | grep -q "[.]${session}[[:space:]]" && break
      sleep 0.1
    done
    if ! screen -ls 2>/dev/null | grep -q "[.]${session}[[:space:]]"; then
      echo "run: timed out starting screen session '$session'" >&2
      return 1
    fi
    sleep 0.3
  fi

  local lockfile="$HOME/Library/Application Support/command-runner/${session}.lock"
  /bin/mkdir -p "${lockfile%/*}" 2>/dev/null || return 1

  local cmd
  printf -v cmd '%q ' "$@"

  if (( detach )); then
    local dcmd
    printf -v dcmd '( cd -- %q && %s ) &' "$workdir" "$cmd"
    /usr/bin/lockf -k -t 30 "$lockfile" screen -S "$session" -p 0 -X stuff "${dcmd}"$'\r'
    return
  fi

  # Stream output back through a FIFO. The Aqua-side shell pipes the command
  # through tee, so it goes both to the screen window and to the FIFO. The
  # command runs in its own process group so signals can be forwarded to it.
  local dir fifo rcfile job pidfile source rc catpid mon=0
  dir=$(/usr/bin/mktemp -d /tmp/ante-run.XXXXXX) || return 1
  fifo="$dir/out"
  rcfile="$dir/rc"
  job="$dir/job"
  pidfile="$dir/pid"
  if ! /usr/bin/mkfifo "$fifo"; then
    rm -rf "$dir"
    return 1
  fi
  printf 'if [[ -n "$ZSH_VERSION" ]]; then setopt monitor 2>/dev/null; else set -m 2>/dev/null; fi\n{ { cd -- %q && %s; printf "%%s" $? > %q; } 2>&1 | /usr/bin/tee %q; } &\njob=$!\npgid=$(ps -o pgid= -p "$job" | tr -d " ")\nselfpgid=$(ps -o pgid= -p $$ | tr -d " ")\n[[ "$pgid" == "$selfpgid" ]] && pgid=\nprintf "%%s\\n" "$pgid" > %q\nwait "$job"\n' \
    "$workdir" "$cmd" "$rcfile" "$fifo" "$pidfile" > "$job"
  printf -v source '. %q &' "$job"

  # Suppress job-control notices for the FIFO reader.
  if [[ -n "$ZSH_VERSION" ]]; then
    setopt localoptions no_monitor
  elif [[ $- == *m* ]]; then
    mon=1
    set +m
  fi

  (
    catpid=
    trap 'p=$(/bin/cat "$pidfile" 2>/dev/null); [[ -n $p ]] && kill -s INT -- "-$p" 2>/dev/null; [[ -n $catpid ]] && kill "$catpid" 2>/dev/null; exit 130' INT
    trap 'p=$(/bin/cat "$pidfile" 2>/dev/null); [[ -n $p ]] && kill -s TERM -- "-$p" 2>/dev/null; [[ -n $catpid ]] && kill "$catpid" 2>/dev/null; exit 143' TERM
    trap 'p=$(/bin/cat "$pidfile" 2>/dev/null); [[ -n $p ]] && kill -s HUP -- "-$p" 2>/dev/null; [[ -n $catpid ]] && kill "$catpid" 2>/dev/null; exit 129' HUP

    /bin/cat "$fifo" &
    catpid=$!

    if ! /usr/bin/lockf -k -t 30 "$lockfile" screen -S "$session" -p 0 -X stuff "${source}"$'\r'; then
      kill "$catpid" 2>/dev/null
      exit 1
    fi

    wait "$catpid"
    rc=$(/bin/cat "$rcfile" 2>/dev/null)
    exit "${rc:-1}"
  )
  rc=$?
  rm -rf "$dir"
  (( mon )) && set -m
  return "$rc"
}

if [[ $- == *i* ]]; then
  secret GH_USER
  secret GH_TOKEN
  secret OPENROUTER_API_KEY

  if ! command -v starship &> /dev/null; then
    starship_url="https://github.com/starship/starship/releases/latest/download"
    if [[ "${OS-}" == "Windows"* ]]; then
      curl -s -LO $starship_url/starship-x86_64-pc-windows-msvc.zip && unzip -o starship-x86_64-pc-windows-msvc.zip -d "$HOME/.local/bin/" && rm starship-x86_64-pc-windows-msvc.zip
    elif [[ "$OSTYPE" == "darwin"* ]]; then
      curl -fsSL $starship_url/starship-aarch64-apple-darwin.tar.gz | tar -xvf - -C "$HOME/.local/bin/"
    else
      curl -fsSL $starship_url/starship-x86_64-unknown-linux-gnu.tar.gz | tar -xvzf - -C "$HOME/.local/bin/"
    fi
  fi
fi

case "$PWD" in
  *[Ss]ystem32*)
    cd "$HOME"
    ;;
esac

alias dot='git --git-dir="$HOME/.files/" --work-tree="$HOME"'
alias dota='dot add -u'
alias dotc='dot cm'
alias dotp='dot pu --recurse-submodules=on-demand'
alias dots='dot st --untracked-files=no'
alias dotu='dot pl'

alias g='git'
alias ga='g add'
alias gi='g ig'
alias gc='g cm'
alias gl='g lo'
alias gm='g ca'
alias gp='g pu'
alias gr='g rb'
alias gs='g st'
alias gu='g pl'
alias gw='g sw'

gsync() {
  g fe "$@":"$@" && g rb "$@"
}

alias z='zeditor'

# On SSH login, reattach to the most recently active detached tmux session;
# if none exists, start a new one.
if [[ -n "$SSH_CONNECTION" && -z "$TMUX" && $- == *i* ]] && command -v tmux &> /dev/null \
   && [[ "$(uname -s)" != Darwin || "$(launchctl managername 2>/dev/null)" != Aqua ]]; then
  detached_id=$(tmux list-sessions -F '#{session_attached} #{session_activity} #{session_id}' 2>/dev/null \
    | awk '$1 == 0 { print $2, $3 }' | sort -rn | head -n1 | cut -d' ' -f2-)
  if [[ -n "$detached_id" ]]; then
    exec tmux -u attach-session -t "$detached_id"
  else
    exec tmux -u new-session
  fi
fi
