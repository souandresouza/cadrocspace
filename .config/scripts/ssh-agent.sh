#!/usr/bin/env bash
# ssh-agent.sh — inicia um ssh-agent persistente num socket fixo.
# Adaptado do script usado no Odyssey Linux.
#
# Uso:
#   ~/.config/scripts/ssh-agent.sh          # garante agente rodando
#   eval "$(~/.config/scripts/ssh-agent.sh --env)"  # imprime exports p/ shell

set -uo pipefail

SOCK="${SSH_AUTH_SOCK:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/ssh-agent.sock}"

if [[ "${1:-}" == "--env" ]]; then
    printf 'export SSH_AUTH_SOCK=%q\n' "$SOCK"
    exit 0
fi

# Agente já responde neste socket?
SSH_AUTH_SOCK="$SOCK" ssh-add -l >/dev/null 2>&1
rc=$?
if [[ $rc -eq 0 || $rc -eq 1 ]]; then
    # 0 = tem chaves, 1 = sem chaves mas agente vivo
    exit 0
fi

# Socket morto ou agente ausente: limpa e sobe novo.
[[ -S "$SOCK" ]] && rm -f "$SOCK"
ssh-agent -a "$SOCK" >/dev/null
