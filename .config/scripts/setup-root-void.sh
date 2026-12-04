#!/bin/sh
# =============================================================================
# setup-root-void.sh — passos do ajuste que exigem root (Void + runit)
# =============================================================================
# Rode UMA vez com:  sudo ~/.config/scripts/setup-root-void.sh
#
# O que faz:
#   1. troca o jogo "tesseract" pelo OCR de verdade + dados pt-BR/en
#   2. instala o swaylock e o driver de input do Xorg (greeter do SDDM)
#   3. configura o SDDM (greeter X11, que já está instalado)
#   4. faz a sessão do mango subir dentro de um D-Bus de sessão
#   5. habilita o serviço sddm no runit
#
# É idempotente: pode rodar de novo sem problema.
# =============================================================================
set -eu

echo "==> 1/5  pacotes"
# O pacote "tesseract" do Void é um JOGO e instala /usr/bin/tesseract, que
# conflita com o OCR. Remove antes de instalar tesseract-ocr.
if xbps-query -l | grep -q '^ii tesseract-[0-9]'; then
    xbps-remove -Ry tesseract
fi
xbps-install -Sy swaylock tesseract-ocr tesseract-ocr-por tesseract-ocr-eng \
    xf86-input-libinput

echo "==> 2/5  config do SDDM"
mkdir -p /etc/sddm.conf.d
cat > /etc/sddm.conf.d/10-local.conf <<'EOF'
[General]
# Greeter em X11 (Xorg já instalado); a sessão do usuário continua Wayland.
DisplayServer=x11
# qtvirtualkeyboard não está instalado; evita o aviso do greeter.
InputMethod=
Numlock=on

[Theme]
Current=elarun
EOF

echo "==> 3/5  sessão do mango com D-Bus"
# Sem isso o mango sobe sem barramento de sessão e mako/portais/polkit não
# funcionam. dbus-run-session cria o bus e exporta DBUS_SESSION_BUS_ADDRESS
# para o mango e todos os filhos.
cat > /usr/share/wayland-sessions/mango.desktop <<'EOF'
[Desktop Entry]
Encoding=UTF-8
Name=Mango
DesktopNames=mango;wlroots
Comment=mango WM
Exec=dbus-run-session -- mango
Icon=mango
Type=Application
EOF

echo "==> 4/5  habilita o SDDM no runit"
if [ ! -e /var/service/sddm ]; then
    ln -s /etc/sv/sddm /var/service/sddm
fi

echo "==> 5/5  conferindo"
sv check dbus >/dev/null 2>&1 || echo "AVISO: serviço dbus não está de pé" >&2
command -v tesseract >/dev/null && tesseract --version 2>&1 | head -1
command -v swaylock >/dev/null && echo "swaylock: $(swaylock --version 2>&1 | head -1)"

echo
echo "Pronto. Reinicie (ou faça logout) para entrar pelo SDDM."
echo "Na tela do SDDM escolha a sessão 'Mango'."
