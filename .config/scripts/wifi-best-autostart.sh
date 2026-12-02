#!/bin/bash
# ~/.config/scripts/wifi-best-autostart.sh
#
# Chamado pelo mango (exec_once em ~/.config/mango/config.conf).
#
# Mantém um verificador leve: a cada 10s lê o sinal da conexão atual pelo
# cache do NetworkManager (~15 ms, sem varredura). Só varre e troca de rede
# se o sinal estiver abaixo de --weak-below (50%), se estiver desconectado
# ou, com -k, se a conexão ficar sem internet. Assim, sair de uma rede fraca
# (ou sem internet) leva segundos, e não minutos.
#
# Log em ~/.cache/wifi-best.log
# O flock evita duplicar o processo quando o config do mango é recarregado.

set -uo pipefail

LOG="$HOME/.cache/wifi-best.log"

# espera o rádio Wi-Fi ficar habilitado (até 20s)
for _ in $(seq 1 20); do
  [[ "$(LC_ALL=C nmcli -t -f WIFI general 2>/dev/null)" == "enabled" ]] && break
  sleep 1
done

printf '== %s  watcher iniciado\n' "$(date '+%F %T')" >> "$LOG"

exec flock -n "$HOME/.cache/wifi-best.lock" \
  "$HOME/.config/scripts/wifi-best.sh" -k --watch 10 >> "$LOG" 2>&1
