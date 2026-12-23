# zmodload zsh/zprof


# Download and install ZINIT
ZINIT_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}/zinit/zinit.git"

if [ ! -d $ZINIT_HOME ]; then
  mkdir -p "$(dirname $ZINIT_HOME)"
  git clone https://github.com/zdharma-continuum/zinit.git "$ZINIT_HOME"
fi
source "${ZINIT_HOME}/zinit.zsh"

# Linux gets its tools from mise: on PATH before anything below looks for them (the dev box's own profile does it already)
MISE_SHIMS="$HOME/.local/share/mise/shims"
if [[ $OSTYPE != darwin* && ":$PATH:" != *":$MISE_SHIMS:"* ]]; then
  export PATH="$MISE_SHIMS:$PATH"
fi

# Prompt
if [ "$TERM_PROGRAM" != "Apple_Terminal" ] && (( $+commands[oh-my-posh] )); then
  eval "$(oh-my-posh init zsh --config $HOME/.config/ohmyposh/zen.toml)"
fi

# Plugins
zinit light zsh-users/zsh-syntax-highlighting
zinit light zsh-users/zsh-completions
zinit light zsh-users/zsh-autosuggestions
# zinit light trapd00r/LS_COLORS
zinit light Aloxaf/fzf-tab

# Snippets
zinit snippet OMZL::git.zsh
zinit snippet OMZP::git
zinit snippet OMZP::sudo
zinit snippet OMZP::docker
zinit snippet OMZP::docker-compose
zinit snippet OMZP::kubectl
zinit snippet OMZP::kubectx
zinit snippet OMZP::command-not-found

# Loading completions
autoload -Uz compinit
for dump in ~/.zcompdump(N.mh+24); do
  compinit
done
compinit -C

# Enable hidden files completion
_comp_options+=(globdots)

zinit cdreplay -q

export EDITOR='nvim'
# Keybindings
bindkey -e
bindkey '^p' history-search-backward
bindkey '^n' history-search-forward

# Word motion on both routes: Alt+arrows (macOS-native) and Ctrl+arrows (PC).
# Ghostty sends these as CSI sequences; zsh only knows ^[b/^[f out of the box.
bindkey '^[[1;3D' backward-word
bindkey '^[[1;3C' forward-word
bindkey '^[[1;5D' backward-word
bindkey '^[[1;5C' forward-word

# Ctrl+S is save everywhere else. stty -ixon stops it freezing the terminal;
# unbinding it stops ZLE answering with forward-i-search instead.
stty -ixon
bindkey -r '^S'

# Enable vi mode
# bindkey -v

# History
HISTSIZE=10000
HISTFILE=~/.zsh_history
SAVEHIST=$HISTSIZE
HISTDUP=erase
setopt appendhistory
setopt sharehistory
setopt hist_ignore_space
setopt hist_ignore_all_dups
setopt hist_save_no_dups
setopt hist_ignore_dups
setopt hist_find_no_dups

# Completion styling
export LS_COLORS="di=34:fi=0:ln=36:pi=33:so=32:bd=34;46:cd=34;43:su=37;41:sg=30;43:tw=30;42:ow=34;42"

zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path ~/.zsh/cache
zstyle ':completion:*:descriptions' format '[%d]'
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}' # case insensitive match
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':fzf-tab:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' menu no #disable default menu in favor of fzf
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'ls --color $realpath'
zstyle ':fzf-tab:complete:__zoxide_z:*' fzf-preview 'ls --color $realpath'
# zstyle ':fzf-tab:*' fzf-preview 'cat $realpath'

# Aliases
alias l='ls -alh --color=auto'
alias ls='ls -alh --color=auto'
alias vim='nvim'
alias v='nvim'
alias c='clear'
alias lg='lazygit'
alias d='docker'

alias -g NE='2>/dev/null'
alias -g NO='>/dev/null' # Redirect stdout to /dev/null
alias -g NUL='>/dev/null 2>&1' # Redirect both stdout and stderr to /dev/null
alias -g C='| clip' # Copy output to the clipboard

# git aliases
alias gaa="git add --all"
alias gap="git add -p"
alias gb="git branch"
alias gcb="git checkout -b"
alias gc="git checkout"
alias gcm="git checkout main"
alias gf="git fetch"
alias gm="git merge"
alias gp="git push"
alias gpf="git push -f"
alias gss="git status"
alias gs="git status -s"
alias glogg="git log --graph --pretty=oneline --decorate --abbrev-commit"
alias glog="git log --pretty=oneline --decorate --abbrev-commit -n 10"
alias gk="git commit -m"
alias gwa="git-worktree-add"

# Shell integrations, for the tools this machine has (a fresh Linux box may lack some)
(( $+commands[fzf] )) && eval "$(fzf --zsh)"
(( $+commands[zoxide] )) && eval "$(zoxide init --cmd cd zsh)"
(( $+commands[atuin] )) && eval "$(atuin init zsh)"

# carapace shell integration
# export NVM_DIR="$HOME/.nvm"
# [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
# [ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

export CARAPACE_BRIDGES='zsh,fish,bash,inshellisense' # optional
zstyle ':completion:*' format $'\e[2;37mCompleting %d\e[m'
# zsh's native completions beat carapace's for these, and carapace's pre-quoted
# matches (compadd -Q) break under fzf-tab on paths with spaces (fzf-tab#503).
export CARAPACE_EXCLUDES='cat,ls,cp,mv,rm,ln,mkdir,touch,head,tail,less,more,open,nvim,vim,git,docker,docker-compose,kubectl'
(( $+commands[carapace] )) && source <(carapace _carapace)

(( $+commands[tms] )) && source <(COMPLETE=zsh tms)

# Paths
export GOPATH=$HOME/go
export PATH="$PATH:$HOME/.local/bin:$GOPATH/bin"

# lazygit reads ~/Library/Application Support/lazygit on macOS (Stow links it there); elsewhere the same file.
# A Linux box is never this Mac, so its prompt names it, also in herdr panes, which are no ssh session.
if [[ $OSTYPE != darwin* ]]; then
  export LG_CONFIG_FILE="$HOME/dotfiles/lazygit/Library/Application Support/lazygit/config.yml"
  export PROMPT_SHOWS_HOST=1
  # GNU ls shows a name with spaces in quotes ('a b.pdf'); the Mac's ls shows it as it is.
  export QUOTING_STYLE=literal
fi

# macOS only: its apps and the paths its installers use
if [[ $OSTYPE == darwin* ]]; then
  export ANDROID_HOME="$HOME/Library/Android/sdk"
  export PATH="$PATH:/usr/local/share/dotnet:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools"
  alias as='aerospace'
  function ff() {
    aerospace list-windows --all | fzf --bind 'enter:execute(bash -c "aerospace focus --window-id {1}")+abort'
  }
fi

# yazi helper function
function y() {
	local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
	yazi "$@" --cwd-file="$tmp"
	if cwd="$(command cat -- "$tmp")" && [ -n "$cwd" ] && [ "$cwd" != "$PWD" ]; then
		builtin cd -- "$cwd"
	fi
	rm -f -- "$tmp"
}

# The clipboard from any machine: pbcopy on macOS, else OSC 52, which the terminal (Ghostty, herdr) takes over ssh too.
# put <box>[:folder] <file or folder>...: copies to the box, into its home unless a folder is given.
# Run again and only what changed goes; a trailing / is dropped, so a folder always arrives as itself.
function put() {
  local to=$1
  shift
  # A trailing / on the folder: else one file sent to a folder not there yet takes the folder's name.
  if [[ $to != *:* ]]; then to="$to:"; elif [[ $to != *[:/] ]]; then to="$to/"; fi
  rsync -az --progress "${@%/}" "$to"
}

function clip() {
  if [[ $OSTYPE == darwin* ]]; then
    pbcopy
  else
    printf '\e]52;c;%s\a' "$(base64 | tr -d '\n')" >"$TTY"
  fi
}

function clear-neovim() {
    rm -rf ~/.local/share/nvim ~/.local/state/nvim ~/.cache/nvim
}

function clear-screen-and-scrollback() {
  echoti civis >"$TTY"
  printf '%b' '\e[H\e[2J\e[3J' >"$TTY"
  echoti cnorm >"$TTY"
  zle redisplay
}
zle -N clear-screen-and-scrollback
bindkey '^Gl' clear-screen-and-scrollback

# Copy current command buffer to the clipboard
function copy-buffer-to-clipboard() {
  echo -n "$BUFFER" | clip
  zle -M "Copied to clipboard"
}
zle -N copy-buffer-to-clipboard
bindkey '^Gc' copy-buffer-to-clipboard

# Open buffer line in editor
autoload -Uz edit-command-line
zle -N edit-command-line
bindkey '^[^M' edit-command-line

bindkey '^z' undo
bindkey '^Y' redo
bindkey ' ' magic-space

# Hooks
autoload -Uz add-zsh-hook

# Then Define separate functions
function auto_venv() {
  # If already in a virtualenv, do nothing
  if [[ -n "$VIRTUAL_ENV" && "$PWD" != *"${VIRTUAL_ENV:h}"* ]]; then
    deactivate
    return  
  fi

  [[ -n "$VIRTUAL_ENV" ]] && return

  local dir="$PWD"
  while [[ "$dir" != "/" ]]; do
    if [[ -f "$dir/.venv/bin/activate" ]]; then
      source "$dir/.venv/bin/activate"
      return
    fi
    dir="${dir:h}"
  done
}

# function auto_nvm() {
#   [[ -f .nvmrc ]] && nvm use
# }

# Dotfiles follow GitHub: every new shell starts scripts/dotfiles-sync.sh in the background, and the
# next prompt shows what a run left to say.
~/dotfiles/scripts/dotfiles-sync.sh </dev/null &>/dev/null &!
function show_dotfiles_sync_notice() {
  local notice=~/.local/state/dotfiles-sync/notice
  if [[ -f $notice ]]; then
    cat $notice
    rm -f $notice
  fi
}

# Register them all
add-zsh-hook chpwd auto_venv
add-zsh-hook precmd show_dotfiles_sync_notice
# add-zsh-hook chpwd auto_nvm


# pnpm, where its installer puts it on each system
if [[ $OSTYPE == darwin* ]]; then
  export PNPM_HOME="$HOME/Library/pnpm"
else
  export PNPM_HOME="$HOME/.local/share/pnpm"
fi
case ":$PATH:" in
  *":$PNPM_HOME/bin:"*) ;;
  *) export PATH="$PNPM_HOME/bin:$PATH" ;;
esac
# pnpm end

# zprof

# Vite+'s node/pnpm shims (pinned by .node-version) go ahead of Homebrew's node, which the vite-plus
# formula pulls in and /etc/zshrc's `brew shellenv` puts first.
path=(~/.vite-plus/bin ${path:#$HOME/.vite-plus/bin})

# Vite+ bin (https://viteplus.dev)
[[ -f ~/.vite-plus/env ]] && . ~/.vite-plus/env
