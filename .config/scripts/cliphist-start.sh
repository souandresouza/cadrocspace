#!/usr/bin/env bash
# =============================================================================
# cliphist-start.sh -- inicia o watcher do cliphist uma vez por sessão
# =============================================================================
# O SUPER+V (clipboard.sh) lê o histórico do cliphist. Sem este watcher, nada
# é gravado e o histórico fica vazio.
#
# Se o cliphist.service do pacote estiver habilitado, usa o próprio systemd
# (instância única). Caso contrário, inicia o watcher direto; o pgrep evita
# duplicar caso ele já esteja rodando.

set -u

UNIT=cliphist.service

if systemctl --user is-enabled "$UNIT" >/dev/null 2>&1; then
    systemctl --user start "$UNIT" >/dev/null 2>&1 || true
    exit 0
fi

if pgrep -f 'wl-paste --watch cliphist store' >/dev/null 2>&1; then
    exit 0
fi

exec wl-paste --watch cliphist store
