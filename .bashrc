#
# ~/.bashrc
#

# Binários locais do usuário (cadrocfile, etc.)
export PATH="$HOME/.local/bin:$PATH"

# SSH agent persistente
export SSH_AUTH_SOCK="${SSH_AUTH_SOCK:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ssh-agent.sock}"
~/.config/scripts/ssh-agent.sh 2>/dev/null

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

alias ls='ls --color=auto'
alias grep='grep --color=auto'
PS1='[\u@\h \W]\$ '
