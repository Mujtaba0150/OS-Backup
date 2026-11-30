# .bashrc

# Source global definitions
if [ -f /etc/bashrc ]; then
    . /etc/bashrc
fi

# User specific environment
if ! [[ "$PATH" =~ "$HOME/.local/bin:$HOME/bin:" ]]; then
    PATH="$HOME/.local/bin:$HOME/bin:$PATH"
fi
export PATH="$HOME/.cargo/bin:/opt/platform-tools:$HOME/.pyenv/bin:/usr/lib/jvm/temurin-17-jdk/bin:$PATH"

# User specific aliases and functions
if [ -d ~/.bashrc.d ]; then
    for rc in ~/.bashrc.d/*; do
        if [ -f "$rc" ]; then
            . "$rc"
        fi
    done
fi
unset rc

# Set a colorful prompt showing the current working directory
PS1='\[\e[38;2;137;226;52m\]\w\[\e[0m\] '

if [ -f /usr/share/bash-completion/bash_completion ]; then
    . /usr/share/bash-completion/bash_completion
fi


# Initialize zoxide
eval "$(zoxide init bash)"

# Initialize thefuck
eval $(thefuck --alias)
eval $(thefuck --alias fk)

# Press Ctrl+R for interactive reverse search
[ -f /usr/share/doc/fzf/examples/key-bindings.bash ] && source /usr/share/doc/fzf/examples/key-bindings.bash

# Use fzf for Ctrl+R reverse search
__fzf_history__() {
  local selected
  selected=$(HISTTIMEFORMAT= history | fzf +s --tac --no-sort --height=40% --reverse --query "$READLINE_LINE")
  if [ -n "$selected" ]; then
    READLINE_LINE=$(echo "$selected" | sed 's/ *[0-9]* *//')
    READLINE_POINT=${#READLINE_LINE}
  fi
}
bind -x '"\C-r": __fzf_history__'
bind '"\t":menu-complete'

# Initialize Oh My Posh
eval "$(oh-my-posh init bash --config ~/.config/oh-my-posh/.wopian.omp.json)"


# Initialize pyenv
# export PYENV_ROOT="$HOME/.pyenv"

# # eval "$(pyenv init --path)"
# # eval "$(pyenv init -)"
# # eval "$(pyenv virtualenv-init -)"

export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$HOME/Documents/Programming/Python/cli/packages/cli/bin:$PATH"
