#!/usr/bin/env bash
#
# wifi-best.sh - conecta na rede Wi-Fi salva com o melhor sinal
#
# Só considera redes que já têm perfil salvo no NetworkManager (as únicas
# para as quais dá para conectar sem digitar senha). Só troca de rede se o
# ganho de sinal for maior que --min-gain, para não ficar pulando entre APs.
# Perfis com "conectar automaticamente" desligado são respeitados (a menos
# que se use --include-manual). Redes ocultas são encontradas pelo BSSID
# registrado em 802-11-wireless.seen-bssids.
#
# Política padrão: enquanto a conexão atual estiver acima de --weak-below
# (padrão 50%), o script não troca de rede — só evita ficar preso numa rede
# fraca. Nesse caso age na hora, respeitando o cooldown. Com --upgrade ele
# também troca por uma rede mais forte mesmo com sinal bom, e aí exige
# --confirm avaliações seguidas. Com --check-internet, uma conexão que fica
# carimbada como "limited"/"none" também dispara troca; a rede abandonada é
# marcada por --bad-for segundos para não ficar pulando entre duas redes
# ruins. O estado fica em ~/.cache/wifi-best.state, então vale entre
# execuções separadas.
#
set -uo pipefail
export LC_ALL=C   # nmcli imprime sim/não conforme o locale; aqui queremos yes/no

IFACE="${IFACE:-}"
MIN_SIGNAL="${MIN_SIGNAL:-30}"     # sinal mínimo (%) para considerar uma rede
MIN_GAIN="${MIN_GAIN:-10}"         # ganho mínimo (%) para trocar de rede
WEAK_BELOW="${WEAK_BELOW:-50}"     # abaixo disso a conexão atual é considerada fraca
SCAN_INTERVAL="${SCAN_INTERVAL:-30}" # no --watch, intervalo mínimo entre varreduras
CHECK_INTERNET=0                   # --check-internet: também reage a "sem internet"
CONNECTIVITY_INTERVAL="${CONNECTIVITY_INTERVAL:-60}" # entre confirmações de suspeita
INTERNET_GRACE=30                  # após trocar, tempo para o NM reavaliar a rede
BAD_FOR="${BAD_FOR:-600}"          # quanto tempo uma rede fica marcada sem internet
COOLDOWN="${COOLDOWN:-300}"        # segundos mínimos entre trocas (persistido)
CONFIRM="${CONFIRM:-2}"            # avaliações seguidas para confirmar a troca
DRY_RUN=0
VERBOSE=0
RESCAN=1
WATCH=0
INCLUDE_MANUAL=0
UPGRADE=0
RESET_STATE=0
NEXT_SCAN_AT=0
INTERNET_PAUSE_UNTIL=0
INTERNET_GRACE_UNTIL=0
LAST_CHECK=0
NOW=0
REASON="none"
declare -gA BAD_SINCE=()
STATE_FILE="${XDG_CACHE_HOME:-$HOME/.cache}/wifi-best.state"
LAST_SWITCH=0
PENDING_PROFILE=""
PENDING_COUNT=0

die()  { printf 'erro: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*"; }
log()  { (( VERBOSE )) && printf '  %s\n' "$*" >&2; return 0; }
trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

usage() {
  cat <<'EOF'
wifi-best.sh - conecta na rede Wi-Fi salva com o melhor sinal

Só considera redes com perfil salvo no NetworkManager (as únicas que
conectam sem pedir senha). Só troca se o ganho passar de --min-gain, para
não ficar pulando entre APs. Perfis com "conectar automaticamente"
desligado ficam de fora, a menos que se use --include-manual. Redes
ocultas são reconhecidas pelo BSSID visto anteriormente. Enquanto a rede
atual estiver acima de --weak-below, não troca: só sai de rede fraca (ou
com --upgrade, que exige --confirm avaliações seguidas). Com
--check-internet também troca quando a rede atual fica sem internet, e
marca a rede ruim por --bad-for segundos para não ficar pulando.

Uso:
  wifi-best.sh                 # avalia e troca se valer a pena
  wifi-best.sh --dry-run -v    # só mostra o que faria
  wifi-best.sh --watch 60      # reavalia a cada 60s

Opções:
  -i, --iface IFACE     interface Wi-Fi (padrão: a conectada, senão a primeira)
  -n, --min-signal N    sinal mínimo em % para considerar uma rede (padrão: 30)
  -g, --min-gain N      ganho mínimo em % para trocar de rede (padrão: 10)
  -b, --weak-below N    sinal da rede atual abaixo do qual vale trocar (padrão: 50)
  -u, --upgrade         também troca por rede mais forte com sinal bom
      --scan-interval N em --watch, mínimo entre varreduras quando fraco (30)
  -k, --check-internet  também troca se a conexão atual ficar sem internet
      --connectivity-interval N  mínimo entre confirmações de suspeita (60)
      --bad-for N       quanto tempo pular rede sem internet (padrão: 600)
  -c, --cooldown N      segundos mínimos entre trocas (padrão: 300; 0 desliga)
      --confirm N       avaliações seguidas para trocar (padrão: 2; 1 = imediato)
      --state-file F    arquivo de estado (padrão: ~/.cache/wifi-best.state)
      --reset-state     esquece pendência/cooldown antes de rodar
  -w, --watch N         reavalia a cada N segundos (0 = uma vez só)
  -m, --include-manual  também considera perfis com autoconnect desligado
      --no-rescan       não força um scan novo, usa a lista em cache
  -d, --dry-run         não conecta, só mostra a decisão
  -v, --verbose         mostra as candidatas e os perfis carregados
  -h, --help            esta ajuda

Saída: 0 = já está na melhor / conectou; 2 = nenhuma rede salva disponível;
       1 = erro.
EOF
}

while (( $# )); do
  case "$1" in
    -i|--iface)        IFACE="${2:?}"; shift 2 ;;
    -n|--min-signal)   MIN_SIGNAL="${2:?}"; shift 2 ;;
    -g|--min-gain)     MIN_GAIN="${2:?}"; shift 2 ;;
    -b|--weak-below)   WEAK_BELOW="${2:?}"; shift 2 ;;
    -u|--upgrade)      UPGRADE=1; shift ;;
    -c|--cooldown)     COOLDOWN="${2:?}"; shift 2 ;;
    --confirm)         CONFIRM="${2:?}"; shift 2 ;;
    --state-file)      STATE_FILE="${2:?}"; shift 2 ;;
    --scan-interval)   SCAN_INTERVAL="${2:?}"; shift 2 ;;
    -k|--check-internet) CHECK_INTERNET=1; shift ;;
    --connectivity-interval) CONNECTIVITY_INTERVAL="${2:?}"; shift 2 ;;
    --bad-for)         BAD_FOR="${2:?}"; shift 2 ;;
    --reset-state)     LAST_SWITCH=0; PENDING_PROFILE=""; PENDING_COUNT=0; RESET_STATE=1; shift ;;
    -w|--watch)        WATCH="${2:?}"; shift 2 ;;
    -m|--include-manual) INCLUDE_MANUAL=1; shift ;;
    --no-rescan)       RESCAN=0; shift ;;
    -d|--dry-run)      DRY_RUN=1; shift ;;
    -v|--verbose)      VERBOSE=1; shift ;;
    -h|--help)         usage; exit 0 ;;
    *)                 die "opção desconhecida: $1 (use --help)" ;;
  esac
done

command -v nmcli >/dev/null || die "nmcli não encontrado (NetworkManager)"

# ---------------------------------------------------------------- interface

pick_iface() {
  local dev _ state
  while IFS=: read -r dev _ state; do
    [[ -z "$dev" ]] && continue
    if [[ "$state" == connected ]]; then echo "$dev"; return 0; fi
  done < <(nmcli -t -f DEVICE,TYPE,STATE device status | awk -F: '$2=="wifi"')
  nmcli -t -f DEVICE,TYPE device status | awk -F: '$2=="wifi"{print $1; exit}'
}

[[ -z "$IFACE" ]] && IFACE=$(pick_iface)
[[ -n "$IFACE" ]] || die "nenhuma interface Wi-Fi encontrada"

# ------------------------------------------------------------------ consultas

# Emite uma linha por BSSID: <sinal>\t<em-uso>\t<bssid>\t<ssid>
# (SSID vazio = rede oculta; o BSSID é o que permite reconhecê-la)
scan_wifi() {
  (( RESCAN )) && nmcli device wifi rescan ifname "$IFACE" >/dev/null 2>&1
  (( RESCAN )) && sleep 1
  nmcli -m multiline -f IN-USE,SIGNAL,BSSID,SSID device wifi list ifname "$IFACE" 2>/dev/null |
  awk '
    function val(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    /^IN-USE:/    { if (bssid != "") print sig "\t" use "\t" bssid "\t" ssid;
                    use = val(substr($0, 8)); sig = ""; bssid = ""; ssid = ""; next }
    /^SIGNAL:/    { sig = val(substr($0, 8)); next }
    /^BSSID:/     { bssid = val(substr($0, 7)); next }
    /^SSID:/      { ssid = val(substr($0, 6)); next }
    END           { if (bssid != "") print sig "\t" use "\t" bssid "\t" ssid }
  '
}

# Carrega os perfis Wi-Fi salvos em variáveis globais:
#   PROFILES[]            nomes dos perfis (ordem do nmcli)
#   P_SSID[perfil]        SSID do perfil
#   P_AC[perfil]          yes/no (connection.autoconnect)
#   P_HIDDEN[perfil]      yes/no (802-11-wireless.hidden)
#   SSID_PROF[ssid]       perfil preferido para cada SSID
#   BSSID_PROF[bssid]     perfil oculto que já foi visto naquele BSSID
load_profiles() {
  local line pname="" ptype="" ssid ac hidden seen b
  declare -ga PROFILES=()
  declare -gA P_SSID=() P_AC=() P_HIDDEN=() SSID_PROF=() BSSID_PROF=()

  add_profile() {
    local p="$1" det
    ssid=""; ac="yes"; hidden="no"; seen=""
    while IFS= read -r det; do
      case "$det" in
        "802-11-wireless.ssid:"*)        ssid=$(trim "${det#*:}") ;;
        "connection.autoconnect:"*)      ac=$(trim "${det#*:}") ;;
        "802-11-wireless.hidden:"*)      hidden=$(trim "${det#*:}") ;;
        "802-11-wireless.seen-bssids:"*) seen=$(trim "${det#*:}") ;;
      esac
    done < <(nmcli -m multiline connection show "$p" 2>/dev/null)

    [[ -n "$ssid" ]] || ssid="$p"      # perfil sem SSID: usa o nome
    P_SSID["$p"]="$ssid"
    P_AC["$p"]="$ac"
    P_HIDDEN["$p"]="$hidden"
    PROFILES+=("$p")
    SSID_PROF["$ssid"]="${SSID_PROF[$ssid]:-$p}"
    if [[ "$hidden" == yes ]]; then
      for b in $seen; do
        b="${b^^}"
        BSSID_PROF["$b"]="${BSSID_PROF[$b]:-$p}"
      done
    fi
    log "perfil '$p' -> ssid '$ssid' (autoconnect=$ac, oculta=$hidden, vistos=${seen:-nenhum})"
  }

  while IFS= read -r line; do
    case "$line" in
      "NAME:"*) pname=$(trim "${line#*:}") ;;
      "TYPE:"*) ptype=$(trim "${line#*:}")
                [[ "$ptype" == wifi || "$ptype" == 802-11-wireless ]] && add_profile "$pname" ;;
    esac
  done < <(nmcli -m multiline -f NAME,TYPE connection show 2>/dev/null)
}

# ------------------------------------------------------------------ avaliação

# Define BEST_SSID, BEST_PROFILE, BEST_SIGNAL, CUR_SSID, CUR_SIGNAL, CUR_MANUAL
evaluate() {
  local rec sig use bssid ssid prof
  local -A best_sig=()

  BEST_SSID=""; BEST_PROFILE=""; BEST_SIGNAL=-1
  CUR_SSID=""; CUR_SIGNAL=-1; CUR_MANUAL=0

  load_profiles
  log "perfis carregados: ${PROFILES[*]:-nenhum}"

  while IFS= read -r rec; do
    # 4 campos separados por tab, preservando campos vazios
    sig="${rec%%$'\t'*}"; rec="${rec#*$'\t'}"
    use="${rec%%$'\t'*}"; rec="${rec#*$'\t'}"
    bssid="${rec%%$'\t'*}"; ssid="${rec#*$'\t'}"
    [[ -z "$sig" ]] && continue

    prof=""
    if [[ -n "$ssid" && -n "${SSID_PROF[$ssid]:-}" ]]; then
      prof="${SSID_PROF[$ssid]}"                    # rede que transmite o nome
    elif [[ -n "$bssid" && -n "${BSSID_PROF[${bssid^^}]:-}" ]]; then
      prof="${BSSID_PROF[${bssid^^}]}"              # rede oculta: casa pelo BSSID
      [[ -z "$ssid" ]] && ssid="${P_SSID[$prof]}"
    fi
    [[ -n "$prof" ]] || continue

    if [[ "$use" == "*" ]]; then
      CUR_SSID="${P_SSID[$prof]}"
      CUR_SIGNAL="$sig"
      [[ "${P_AC[$prof]}" == no ]] && CUR_MANUAL=1
      log "conectado em '$CUR_SSID' ($sig%) via perfil '$prof'"
    fi

    if (( sig > ${best_sig[$prof]:--1} )); then
      best_sig["$prof"]="$sig"
    fi
  done < <(scan_wifi)

  # melhor perfil (já é o melhor BSSID de cada um) acima do sinal mínimo
  local p
  for p in "${PROFILES[@]}"; do
    [[ -n "${best_sig[$p]:-}" ]] || continue
    [[ "${P_AC[$p]}" == no && $INCLUDE_MANUAL -eq 0 ]] && continue   # manual
    if (( ${BAD_SINCE[${P_SSID[$p]}]:-0} > NOW )); then
      log "pulando '${P_SSID[$p]}' (marcada sem internet por mais $(( ${BAD_SINCE[${P_SSID[$p]}]} - NOW ))s)"
      continue
    fi
    (( best_sig[$p] >= MIN_SIGNAL )) || continue
    if (( best_sig[$p] > BEST_SIGNAL )); then
      BEST_SSID="${P_SSID[$p]}"
      BEST_PROFILE="$p"
      BEST_SIGNAL="${best_sig[$p]}"
    fi
  done

  (( VERBOSE )) || return 0
  local marks="" out="" l
  for p in "${PROFILES[@]}"; do
    [[ -n "${best_sig[$p]:-}" ]] || continue
    marks=""
    [[ "${P_HIDDEN[$p]}" == yes ]] && marks+=" [oculta]"
    [[ "${P_AC[$p]}" == no ]] && marks+=" [manual]"
    out+=$(printf '%3s%%  %s%s\n' "${best_sig[$p]}" "${P_SSID[$p]}" "$marks")$'\n'
  done
  if [[ -n "$out" ]]; then
    log "redes salvas visíveis:"
    while IFS= read -r l; do log "  $l"; done < <(printf '%s' "$out" | sort -rn)
  fi
}

# Sinal da conexão atual lendo só o cache do NM (sem varredura): ~15 ms.
# Define CUR_SSID/CUR_SIGNAL; retorna 1 se não há conexão ativa.
peek_current() {
  CUR_SSID=""; CUR_SIGNAL=-1
  local rec sig use ssid
  while IFS= read -r rec; do
    sig="${rec%%$'\t'*}"; rec="${rec#*$'\t'}"
    use="${rec%%$'\t'*}"; ssid="${rec#*$'\t'}"
    [[ "$use" == "*" && -n "$ssid" ]] || continue
    CUR_SSID="$ssid"
    CUR_SIGNAL="$sig"
    return 0
  done < <(nmcli -m multiline -f IN-USE,SIGNAL,SSID device wifi list ifname "$IFACE" --rescan no 2>/dev/null |
           awk '
             function val(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
             /^IN-USE:/ { if (bssid != "") print sig "\t" use "\t" ssid;
                          use = val(substr($0, 8)); sig = ""; ssid = ""; bssid = "x"; next }
             /^SIGNAL:/ { sig = val(substr($0, 8)); next }
             /^SSID:/   { ssid = val(substr($0, 6)); next }
             END        { if (bssid != "") print sig "\t" use "\t" ssid }
           ')
  return 1
}

# -------------------------------------------------------------- estado (anti-oscilação)

load_state() {
  [[ -n "$STATE_FILE" && -r "$STATE_FILE" ]] || return 0
  local line
  while IFS= read -r line; do
    case "$line" in
      last_switch=*)     LAST_SWITCH="${line#*=}" ;;
      pending_profile=*) PENDING_PROFILE="${line#*=}" ;;
      pending_count=*)   PENDING_COUNT="${line#*=}" ;;
      pause=*)           INTERNET_PAUSE_UNTIL="${line#*=}" ;;
      grace=*)           INTERNET_GRACE_UNTIL="${line#*=}" ;;
      bad=*)             # bad=<epoch>\t<ssid>
                         local v="${line#bad=}"
                         BAD_SINCE["${v#*$'\t'}"]="${v%%$'\t'*}" ;;
    esac
  done < "$STATE_FILE"
  [[ "$LAST_SWITCH" =~ ^[0-9]+$ ]] || LAST_SWITCH=0
  [[ "$PENDING_COUNT" =~ ^[0-9]+$ ]] || PENDING_COUNT=0
  [[ "$INTERNET_PAUSE_UNTIL" =~ ^[0-9]+$ ]] || INTERNET_PAUSE_UNTIL=0
  [[ "$INTERNET_GRACE_UNTIL" =~ ^[0-9]+$ ]] || INTERNET_GRACE_UNTIL=0
  local ss now; now=$(date +%s)
  (( INTERNET_PAUSE_UNTIL > now )) || INTERNET_PAUSE_UNTIL=0
  (( INTERNET_GRACE_UNTIL > now )) || INTERNET_GRACE_UNTIL=0
  for ss in "${!BAD_SINCE[@]}"; do
    [[ "${BAD_SINCE[$ss]}" =~ ^[0-9]+$ ]] && (( BAD_SINCE[$ss] > now )) && continue
    unset 'BAD_SINCE[$ss]'
  done
}

save_state() {
  (( DRY_RUN )) && return 0
  [[ -n "$STATE_FILE" ]] || return 0
  local dir tmp
  dir=$(dirname "$STATE_FILE")
  mkdir -p "$dir" 2>/dev/null || return 0
  tmp="$STATE_FILE.tmp.$$"
  {
    printf 'last_switch=%s\n' "$LAST_SWITCH"
    printf 'pending_profile=%s\n' "$PENDING_PROFILE"
    printf 'pending_count=%s\n' "$PENDING_COUNT"
    (( INTERNET_PAUSE_UNTIL > 0 )) && printf 'pause=%s\n' "$INTERNET_PAUSE_UNTIL"
    (( INTERNET_GRACE_UNTIL > 0 )) && printf 'grace=%s\n' "$INTERNET_GRACE_UNTIL"
    local ss now; now=$(date +%s)
    for ss in "${!BAD_SINCE[@]}"; do
      (( ${BAD_SINCE[$ss]:-0} > now )) || continue
      printf 'bad=%s\t%s\n' "${BAD_SINCE[$ss]}" "$ss"
    done
  } > "$tmp" 2>/dev/null && mv -f "$tmp" "$STATE_FILE"
}

reset_pending() {
  PENDING_PROFILE=""
  PENDING_COUNT=0
  save_state
}

# 0 = pode trocar agora; 1 = precisa de mais confirmações (CONFIRM_MSG)
confirm_candidate() {
  (( CONFIRM <= 1 )) && return 0
  local next
  if [[ "$PENDING_PROFILE" == "$BEST_PROFILE" ]]; then
    next=$(( PENDING_COUNT + 1 ))
  else
    next=1
  fi
  if (( next < CONFIRM )); then
    if (( ! DRY_RUN )); then
      PENDING_PROFILE="$BEST_PROFILE"
      PENDING_COUNT=$next
      save_state
    fi
    CONFIRM_MSG="candidata '$BEST_SSID' (${BEST_SIGNAL}%) confirmando: ${next}/${CONFIRM}"
    return 1
  fi
  return 0
}

# ------------------------------------------------------------------- conexão

connect() {
  local profile="$1"
  if (( DRY_RUN )); then
    info "conectaria em '$profile' (ssid '$BEST_SSID', sinal $BEST_SIGNAL%)"
    return 0
  fi
  info "conectando em '$profile' (ssid '$BEST_SSID', sinal $BEST_SIGNAL%)..."
  nmcli --wait 30 connection up "$profile" ifname "$IFACE" >/dev/null 2>&1 ||
    nmcli --wait 30 connection up "$profile" >/dev/null
  sleep 1
  if nmcli -t -f NAME connection show --active | grep -qxF -- "$profile"; then
    info "ok: conectado em '$profile'"
    return 0
  fi
  printf 'falha ao conectar em %s\n' "$profile" >&2
  return 1
}

# 0 = internet ok (ou indeterminado); 1 = sem internet (none/limited)
# Usa o cache do NM (20 ms, sem tráfego). Só força uma checagem de verdade
# quando o cache já indica problema — assim rede saudável não gera probe.
internet_ok() {
  local st
  if (( NOW < INTERNET_PAUSE_UNTIL )); then
    log "checagem de internet pausada por $(( INTERNET_PAUSE_UNTIL - NOW ))s"
    return 0
  fi
  if (( NOW < INTERNET_GRACE_UNTIL )); then
    log "aguardando o NetworkManager reavaliar a conexão ($(( INTERNET_GRACE_UNTIL - NOW ))s)"
    return 0
  fi
  st=$(nmcli -t -f CONNECTIVITY general 2>/dev/null)
  case "$st" in
    none|limited)
      if (( NOW - LAST_CHECK >= CONNECTIVITY_INTERVAL )); then
        st=$(nmcli networking connectivity check 2>/dev/null)
        LAST_CHECK=$NOW
      fi
      ;;
  esac
  log "conectividade: ${st:-desconhecida}"
  case "$st" in
    none|limited) return 1 ;;
  esac
  return 0
}

run_once() {
  NOW=$(date +%s)
  REASON="none"

  if peek_current; then
    if (( CUR_SIGNAL < WEAK_BELOW )); then
      REASON="weak"
      if (( ! VERBOSE && ! UPGRADE )); then
        if (( SCAN_INTERVAL > 0 && NOW < NEXT_SCAN_AT )); then
          log "rede fraca ('$CUR_SSID' ${CUR_SIGNAL}%), próxima varredura em $(( NEXT_SCAN_AT - NOW ))s"
          return 0
        fi
        NEXT_SCAN_AT=$(( NOW + SCAN_INTERVAL ))
      fi
    elif (( CHECK_INTERNET )) && ! internet_ok; then
      REASON="internet"
      if (( ! VERBOSE && ! UPGRADE )); then
        if (( NOW < NEXT_SCAN_AT )); then
          log "sem internet em '$CUR_SSID', próxima tentativa em $(( NEXT_SCAN_AT - NOW ))s"
          return 0
        fi
        NEXT_SCAN_AT=$(( NOW + CONNECTIVITY_INTERVAL ))
      fi
    elif (( ! VERBOSE && ! UPGRADE )); then
      [[ -n "$PENDING_PROFILE" ]] && reset_pending
      log "conexão ok: '$CUR_SSID' (${CUR_SIGNAL}% >= ${WEAK_BELOW}%)"
      return 0
    fi
  else
    REASON="disconnected"
  fi

  evaluate

  if [[ "$BEST_SSID" == "" ]]; then
    if [[ "$REASON" == internet ]]; then
      INTERNET_PAUSE_UNTIL=$(( NOW + BAD_FOR ))
      reset_pending
      printf "sem internet em '%s' e nenhuma rede salva visível\n" "$CUR_SSID" >&2
    else
      reset_pending
      printf 'nenhuma rede salva visível com sinal >= %s%%\n' "$MIN_SIGNAL" >&2
    fi
    return 2
  fi

  if (( CUR_MANUAL && ! INCLUDE_MANUAL )); then
    reset_pending
    info "conectado manualmente em '$CUR_SSID' (perfil sem autoconnect), não mexo"
    return 0
  fi

  if [[ "$CUR_SSID" == "$BEST_SSID" ]]; then
    if [[ "$REASON" == internet ]]; then
      INTERNET_PAUSE_UNTIL=$(( NOW + BAD_FOR ))
      reset_pending
      info "sem internet em '$CUR_SSID' e nenhuma outra rede salva disponível (pausa ${BAD_FOR}s)"
    else
      reset_pending
      info "já na melhor rede salva: '$CUR_SSID' (${CUR_SIGNAL}%)"
    fi
    return 0
  fi

  # sinal bom: não troca (só com --upgrade ou se estiver sem internet)
  if (( ! UPGRADE && CUR_SIGNAL >= WEAK_BELOW )) && [[ "$REASON" != internet ]]; then
    reset_pending
    log "conexão ok: '$CUR_SSID' (${CUR_SIGNAL}% >= ${WEAK_BELOW}%), não troco"
    return 0
  fi

  # sem conexão: conecta direto, sem confirmação nem cooldown
  if [[ -z "$CUR_SSID" ]]; then
    info "sem conexão ativa"
    connect "$BEST_PROFILE" || return 1
    LAST_SWITCH=$(date +%s); NEXT_SCAN_AT=0
    INTERNET_GRACE_UNTIL=$(( LAST_SWITCH + INTERNET_GRACE )); LAST_CHECK=0
    reset_pending
    return 0
  fi

  if [[ "$REASON" == internet ]]; then
    log "trocando por falta de internet: '$CUR_SSID' (${CUR_SIGNAL}%) -> '$BEST_SSID' (${BEST_SIGNAL}%)"
  else
    local gain=$(( BEST_SIGNAL - CUR_SIGNAL ))
    if (( gain < MIN_GAIN )); then
      reset_pending
      info "mantendo '$CUR_SSID' (${CUR_SIGNAL}%): '$BEST_SSID' só tem ${BEST_SIGNAL}% (+${gain}%, mínimo +${MIN_GAIN}%)"
      return 0
    fi
  fi

  # sem internet: não espera cooldown (a marcação em BAD_SINCE já evita ping-pong)
  if [[ "$REASON" != internet ]] && (( COOLDOWN > 0 && LAST_SWITCH > 0 )); then
    local waited=$(( NOW - LAST_SWITCH ))
    if (( waited < COOLDOWN )); then
      reset_pending
      info "em cooldown (${waited}s de ${COOLDOWN}s) para trocar '$CUR_SSID' -> '$BEST_SSID'"
      return 0
    fi
  fi

  # rede fraca/sem internet: age na hora. --upgrade pede confirmação.
  if (( UPGRADE )) && ! confirm_candidate; then
    info "$CONFIRM_MSG"
    return 0
  fi

  local old_ssid="$CUR_SSID"
  if [[ "$REASON" == internet ]]; then
    BAD_SINCE["$old_ssid"]=$(( NOW + BAD_FOR ))
    info "marcando '$old_ssid' sem internet por ${BAD_FOR}s"
  fi
  connect "$BEST_PROFILE" || { reset_pending; return 1; }
  LAST_SWITCH=$(date +%s); NEXT_SCAN_AT=0
  INTERNET_GRACE_UNTIL=$(( LAST_SWITCH + INTERNET_GRACE )); LAST_CHECK=0
  reset_pending
  return 0
}

if (( RESET_STATE )); then
  rm -f "$STATE_FILE" 2>/dev/null
fi
load_state

if (( WATCH > 0 )); then
  trap 'exit 0' INT TERM
  while :; do
    run_once || true
    sleep "$WATCH"
  done
else
  run_once
fi
