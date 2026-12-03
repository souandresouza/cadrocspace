# Changelog

Formato baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/).

## [Não lançado]

### Adicionado

- `scripts/detect-keyboard.py`: lista as teclas expostas pelo HID do teclado e,
  opcionalmente, reconhece teclas em fotos com ImageMagick + Tesseract.
- `.bashrc`: funções `www` (abre URL/termo no w3m) e `ddg` (busca no
  DuckDuckGo).
- `colors/sddm-colors.sh`: gera `~/.local/state/cadrocspace/sddm/theme.conf`
  (cores, fonte e wallpaper) para o tema de login do Cadroc, com contraste
  mínimo garantido (texto 7:1, secundário 6:1, botão 4.5:1) e sugestão do
  wallpaper atual. O tema aplica o arquivo com `installer.sh --recolor`.
- `run-scripts.sh` exporta `CADROC_WALLPAPER` e inclui `sddm` na lista de
  renderizadores (depois de `cadroc`, que atualiza o `ACCENT_COLOR`).
- `docs/troubleshooting.md`: problemas reais de instalação e de sessão
  (listas, monitores, fontes, screen share, file picker) com diagnóstico.
- `check.sh --lists`: confere se cada pacote de `lista_pacman.txt` existe nos
  repos oficiais e se cada um de `lista_aur.txt` existe no AUR (rede
  necessária; fora do `--all` para não quebrar uso offline). Foi o que pegou o
  `yay-bin-debug` inexistente.
- `.config/mpv/mpv.conf` e alvo `mpv` no `deploy.sh`: configuração do player
  agora versionada e copiada para `~/.config/mpv`.
- `defaults/`: fonte versionada dos arquivos de tema gerados (cores, waybar,
  monitor) que deixam de ser versionados em `.config`.
- `deploy.sh`: semeia de `defaults/` os arquivos gerados que faltarem e os
  exclui do push/pull/`--prune` (fim do drift a cada troca de wallpaper).
- `scripts/detect-monitors.sh`: gera `monitor_rule` a partir do `wlr-randr`.
- `scripts/polkit-agent.sh`: inicia o primeiro agente polkit disponível
  (KDE, GNOME, MATE, XFCE).
- `CHANGELOG.md` para registrar as mudanças do projeto.
- Limpeza de 2026-11-11 no `deploy.sh`/`install.sh`: nome do projeto e cache passam a ser `cadrocspace`.

### Portabilidade

- Monitores saem do `config.conf` para `~/.config/mango/monitor.conf`, fora do
  git e gerado por máquina (o repo não fixa mais `eDP-1`/`HDMI-A-1`).
- `battery_tracker.sh` e a Waybar detectam a primeira bateria em
  `/sys/class/power_supply` (sem `BAT1` fixo); log vai para
  `~/.local/state/cadrocspace/battery/`.
- `wlsunset.sh`: coordenadas e temperaturas configuráveis por
  `WLSUNSET_LAT`/`WLSUNSET_LON`/`WLSUNSET_DAY`/`WLSUNSET_NIGHT`.
- Fonte do zathura vem do estado do tema (`FONT_FAMILY`/`FONT_SIZE`) em vez de
  `inconsolata 15`, que não estava nas listas de pacotes.
- Polkit deixa de depender do caminho fixo do agente do KDE.

### Renomeado

- `mango-dotfiles` → **Cadroc** (`cadrocspace`): repositório, README, URLs de clone e diretório de cache
  (`~/.cache/cadrocspace`). O histórico do git é o mesmo.

### Alterado

- `scripts/wallpapers/default-dark.sh`: wallpaper padrão passa a usar a paleta
  roxo/magenta (`#100E16`, `#381848`, `#5A1D60`, `#9727A3`, `#CA45D0`) em vez
  do laranja/azul; a imagem continua sendo gerada só com gradientes do
  ImageMagick, sem arte de terceiros.
- `.config/mango/bind.conf`: `SUPER+SHIFT+O` abre o teclado virtual (`osk.sh`);
  removidos os atalhos duplicados com `ALT` (`ALT+space`, `ALT+Return`,
  `ALT+q`) e o bind de QR code (`SUPER+SHIFT+PRINT`).
- `.config/kitty/kitty.conf`: `Ctrl+Shift+Y` abre a URL sob o cursor no w3m em
  uma nova aba.
- `lista_pacman.txt`: adicionados `terminus-font` e `w3m`.
- `defaults/mango/waybar.jsonc`: tooltip do relógio passa a mostrar só o ano (`{:L%Y}`) em vez de ano e mês (`{:L%Y %B}`).
- `scripts/exit.sh`: removido o ramo `hyprctl dispatch exit`; saída usa `mmsg dispatch quit` (mango) com fallback para `swaymsg`/`loginctl`.
- `scripts/random-wallpaper.sh`: resolução do monitor vem de `mmsg get all-monitors` (IPC do mango), com fallback `wlr-randr`; removidos `hyprctl` e `xrandr`.
- `scripts/color_picker.sh`: backend passou a ser `grim` + `slurp` + `imagemagick` (wlroots, sem Hyprland); conversão para HEX/RGB/HSV feita localmente, resultado copiado com `wl-copy`.
- `.config/mango/rule.conf`: removida a layer rule específica do `hyprpicker`.
- `lista_pacman.txt`: `hyprpicker` removido (pacote e `hyprutils` desinstalados do sistema).
- `README.md`: atalhos, estrutura de scripts, monitores e arquivos gerados
  atualizados; seção e referências ao cadrocfile removidas.
- `screenshots/mango-waybar.png`: nova captura da sessão.

### Removido

- `.config/mango/rule.conf`: removida a `window_rule` de `app_id:obs` (OBS fora do escopo).
- `VIABILIDADE.md` saiu do repositório: era um documento interno de avaliação,
  não parte do projeto publicado. O conteúdo permanece no histórico do git.
- Dependência de `hyprpicker` no conta-gotas; a stack não tem mais nada de Hyprland.
- `scripts/wifi-best.sh`, `scripts/wifi-best-autostart.sh` e o autostart em
  `config.conf`: removidos por causarem desconexões e reconexões frequentes no
  Wi-Fi (`Reason: 3=DEAUTH_LEAVING`). O NetworkManager volta a cuidar sozinho da
  escolha da rede.
- Referências ao `cadrocfile` (`README`, `install.sh --cadrocfile`, `check.sh` e
  `.bashrc`): removidas; `SUPER+E` abre o Thunar.
- Bind duplicado `SUPER+SHIFT+B` e as `window_rule` exclusivas do Firefox: o
  navegador é aberto por `SUPER+B` e coberto pelas regras genéricas.

### Corrigido

- `SUPER+V` (histórico do `cliphist`) ficava sempre vazio: o watcher
  `wl-paste --watch cliphist store` não era iniciado. Agora o `exec_once` do
  mango chama `scripts/cliphist-start.sh`, que evita watcher duplicado quando o
  `cliphist.service` do pacote já está ativo.
- `SHIFT+Print` não fazia nada: o bind chamava `screenshot.sh annotate`, mas o
  modo `annotate` não existia. O script agora captura a região com `slurp` e
  abre o `satty` para anotação, salvando e copiando o resultado.
- `mpv` fechava ao passar o mouse na janela: `gpu-api=opengl` evita o SIGSEGV
  do `libvulkan_radeon` (RADV) ao renderizar o OSC/OSD com `gpu-next`/Vulkan
  (bug upstream mpv#18588).
- `lista_aur.txt`/`install.sh --update-lists`: pacotes `*-debug` de split
  packages (`yay-bin-debug`) não entram mais nas listas — não existem como
  entrada no AUR e fariam `install.sh --aur` falhar em máquina limpa.
- `scripts/colors/telegram-colors.sh`: remoção do `xrandr` (X11) no cálculo do
  tamanho do fundo — usa `mmsg get all-monitors`; e ImageMagick 7 chamado como
  `magick`/`magick identify` (sem o verbo `convert` depreciado).
- `scripts/color_picker.sh`: `--apply` apontava para `gen_style.sh`/`apply_style.sh`, que não existem mais; agora dispara `run-scripts.sh` (reaplica o tema a partir do wallpaper atual).
