HISTFILE=~/.zsh-histfile
HISTSIZE=1000
SAVEHIST=1000
setopt autocd extendedglob
unsetopt beep
bindkey -e
# End of lines configured by zsh-newuser-install

HISTDUP=erase
setopt appendhistory
setopt sharehistory
setopt hist_ignore_space
setopt hist_ignore_all_dups
setopt hist_save_no_dups
setopt hist_find_no_dups

zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'

# Source global definitions if present
if [ -f /etc/zshrc ]; then
    source /etc/zshrc
fi

export JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$(which javac)")")")"

export HADOOP_HOME=/opt/hadoop-3.5.0
export HADOOP_CONF_DIR=$HADOOP_HOME/etc/hadoop

export PATH="$HOME/.local/bin:$HOME/bin:$HOME/.cargo/bin:/opt/platform-tools:$HOME/.pyenv/bin:/usr/lib/jvm/temurin-17-jdk/bin:$HOME/Documents/Programming/Python/cli/packages/cli/bin:$JAVA_HOME/bin:$HADOOP_HOME/bin:$HADOOP_HOME/sbin:$PATH"

# User specific aliases and functions
if [ -d ~/.zshrc.d ]; then
    for rc in ~/.zshrc.d/*; do
        if [ -f "$rc" ]; then
            source "$rc"
        fi
    done
fi
unset rc

# Set the directory we want to store zinit and plugins
ZINIT_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}/zinit/zinit.git"

# Download Zinit, if it's not there yet
if [ ! -d "$ZINIT_HOME" ]; then
   mkdir -p "$(dirname $ZINIT_HOME)"
   git clone https://github.com/zdharma-continuum/zinit.git "$ZINIT_HOME"
fi

# Source/Load zinit
source "${ZINIT_HOME}/zinit.zsh"

# Initialize zoxide
eval "$(zoxide init zsh)"

# Initialize thefuck
eval "$(thefuck --alias)"
eval "$(thefuck --alias fk)"

# Press Ctrl+R for interactive reverse search
if [ -f /usr/share/fzf/shell/key-bindings.zsh ]; then
    source /usr/share/fzf/shell/key-bindings.zsh
elif [ -f /usr/share/doc/fzf/examples/key-bindings.zsh ]; then
    source /usr/share/doc/fzf/examples/key-bindings.zsh
fi

# Initialize Oh My Posh
eval "$(oh-my-posh init zsh --config ~/.config/oh-my-posh/.wopian.omp.json)"

# Load completions
autoload -Uz compinit
compinit

# Plugins
zinit light zsh-users/zsh-syntax-highlighting
zinit light zsh-users/zsh-completions
zinit light zsh-users/zsh-autosuggestions
zinit light Aloxaf/fzf-tab

# Autosuggestions: use shell history only
ZSH_AUTOSUGGEST_STRATEGY=(history)

# fzf-tab
zstyle ':completion:*' menu no
zstyle ':fzf-tab:complete:z:*' fzf-preview 'eza -1 --group-directories-first --git --git-repos -h --no-permissions --no-user -s type --icons always --color always -a --sort type $realpath'
zstyle ':fzf-tab:*' fzf-bindings 'right:accept'

# ─────────────────────────────────────────────────────────────────────────────
# Custom Tab / Shift+Tab behavior
#
# Tab:
#   1. Accept zsh-autosuggestions history suggestion if one exists
#   2. Otherwise open fzf-tab
#
# Shift+Tab:
#   Always open fzf-tab
# ─────────────────────────────────────────────────────────────────────────────

# Custom Tab key behavior: Clear conflicting widgets and bind safely
ZSH_AUTOSUGGEST_CLEAR_WIDGETS+=("expand-or-complete")

_smart_tab() {
    # Check if a history autosuggestion actually exists on screen
    if [[ -n "$POSTDISPLAY" ]]; then
        zle autosuggest-accept
    else
        # Force default tab completion menu safely
        zle fzf-tab-complete
    fi
}
zle -N _smart_tab
bindkey '^I' _smart_tab

# Shift+Tab / BackTab
bindkey '^[[Z' fzf-tab-complete

# Make thefuck run automatically on syntax error
command_not_found_handler() {
  command thefuck -- "$@"
}

# Word movement
bindkey '^[[1;5C' forward-word
bindkey '^[[1;5D' backward-word
bindkey '^H' backward-kill-word

# History search
bindkey '^[[A' history-search-backward
bindkey '^[[B' history-search-forward