# dotfiles

Персональные конфиги Fedora Sway и macOS из одного репо: общая машина установки,
платформенные конфиги в `platform/<платформа>/`.

## Установка

Fedora: установленная Fedora Sway, вход в сессию Sway, сеть. macOS: свежая система и сеть;
git при первом запуске предложит установить Command Line Tools.

```bash
git clone https://github.com/s3nn1k/dotfiles.git ~/dotfiles
~/dotfiles/scripts/install.sh
```

Список шагов и точечный запуск:

```bash
~/dotfiles/scripts/install.sh --list
~/dotfiles/scripts/install.sh <шаг>
```

Платформа определяется по uname, иначе - переменная `DOTFILES_PLATFORM`. Повторный запуск
идемпотентен: симлинки и seed-конфиги пропускаются, репозитории подтягиваются pull'ом.

## Секреты

`scripts/unlock-gitcrypt.sh` - ключ credentials; после него раскладка секретов и права
применяются сами (на Fedora перезапускается шаг mihomo).

## Структура

- `scripts/install.sh` - диспетчер: гард платформы, шаги по STEP_ORDER, финальные заметки.
- `install/` - общая машина: `lib.sh` (симлинки, seed, retry, клоны, git-crypt) и общие
  шаги configs, git, herdr, neovim, pi-agent, projects, credentials, obsidian.
- `platform/<платформа>/lib.sh` - гард платформы, STEP_ORDER, FINISH_NOTES и хуки
  (preflight, git, herdr, configs, pi-runtime, projects, after-unlock).
- `platform/fedora/` - Sway, foot, waybar, rofi, mihomo, темы, kanata-раскладка,
  systemd-юниты ssh-agent и git-sync; пакеты всех шагов ставит шаг `base` (список зеркален
  Brewfile), docker - сервис и группа, librewolf - конфиги и политики.
- `platform/macos/` - Brewfile (весь софт, включая pi), aerospace, iTerm2.
- `zshrc`, `zprofile`, `gitconfig`, `psqlrc`, `herdr/`, `omp/`, `keepassxc/` - общие
  конфиги, линкуются или seed-ятся в дом.
- `scripts/git-sync.sh` - фоновый синк git-репозиториев (Fedora: таймер git-sync.timer).

## Ручные шаги после установки

- Fedora: выйти и войти в сессию (zsh, группа docker); профили LibreWolf создать в панели
  браузера и перезапустить `scripts/install.sh librewolf`; смена подписки VPN -
  `~/credentials/mihomo/subscription-url` + `scripts/install.sh mihomo`.
- macOS: залогиниться в Happ (TUN-режим, обход локальных сетей); AirPlay-ресивер OFF
  (System Settings -> General -> AirDrop & Handoff); токены агента из
  `~/credentials/agents-credentials/`; `mcp.json` -> `~/.pi/agent/mcp.json`; после правки
  `herdr/config.toml` - `herdr server reload-config`.

## Связанные репо

- https://github.com/s3nn1k/nvim - конфиг Neovim (шаг neovim)
- https://github.com/s3nn1k/pi-agent - pi и расширения (шаг pi-agent)
- https://github.com/s3nn1k/pi-sandbox - обёртка pi и bridge herdr (шаг projects)
- https://github.com/s3nn1k/kanata-nova-42 - раскладка (шаг keyboard на Fedora)
- https://github.com/s3nn1k/credentials - git-crypt секреты (шаг credentials)
