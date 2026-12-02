# ~/.bashrc

# Binários locais do usuário (cadrocfile, etc.)
export PATH="$HOME/.local/bin:$PATH"

# SSH agent persistente
export SSH_AUTH_SOCK="${SSH_AUTH_SOCK:-$HOME/.ssh/agent.sock}"
~/.config/scripts/ssh-agent.sh 2>/dev/null

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

# www <url|termo>  — abre no w3m ou busca no DuckDuckGo
www() {
    if [ "$#" -eq 0 ]; then
        w3m
        return
    fi

    case "$1" in
        *://*)
            w3m "$@" ;;
        www.*)
            w3m "https://$@" ;;
        *.*|localhost*)
            # domínio sem esquema, ex.: archlinux.org ou localhost:3000
            if [ "$#" -eq 1 ]; then
                case "$1" in
                    localhost*) w3m "http://$1" ;;
                    *)          w3m "https://$1" ;;
                esac
            else
                ddg "$@"
            fi ;;
        *)
            ddg "$@" ;;
    esac
}

# ddg <termo>  — busca no DuckDuckGo
ddg() {
    w3m "https://html.duckduckgo.com/html/?q=$(printf '%s' "$*" | jq -sRr @uri)"
}

alias ls='ls --color=auto'
alias grep='grep --color=auto'
PS1='[\u@\h \W]\$ '
