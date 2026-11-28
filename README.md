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

Платформа - из переменной `DOTFILES_PLATFORM`, иначе по uname. Повторный запуск
идемпотентен: симлинки и seed-конфиги пропускаются, репозитории подтягиваются pull'ом.

## Переезд со старого репо

Fedora-машина со старым `~/dotfiles-fedora` (mac уже на `~/dotfiles`): перед первым
запуском сними ссылки, ведущие в старый каталог - сначала посмотри список, затем удали:

```bash
find ~ -name .git -prune -o -type l -lname "$HOME/dotfiles-fedora/*" -print
find ~ -name .git -prune -o -type l -lname "$HOME/dotfiles-fedora/*" -exec rm -- {} +
```

Если старый клон лежал в другом месте - подставь его путь. Если на месте ссылки лежит
реальный файл - перенеси его вручную. Затем `scripts/install.sh`.

## Секреты

`scripts/unlock-gitcrypt.sh` - ключ credentials; после него раскладка секретов и права
применяются сами (на Fedora перезапускается шаг mihomo).

## pi

Шаг `projects` клонирует конфиг в `~/.pi/agent` и ставит pi managed-инсталлятором
(https://pi.dev/install.sh; повторный запуск пропускается по маркеру managed-install).
Обновление: `~/.pi/agent/bin/pi update --extensions`. pi-sandbox клонируется рядом и
ставится тем же шагом при доступном docker; на Fedora после первого перелогина (группа
docker) повтори `scripts/install.sh projects`.

## Структура

- `scripts/install.sh` - диспетчер: гард платформы, шаги по STEP_ORDER, финальные заметки.
- `install/` - общая машина: `lib.sh` (симлинки, seed, retry, клоны, git-crypt) и общие
  шаги keepassxc (seed по пути платформы), configs, git, herdr, neovim, projects (pi,
  репо, pi-sandbox), credentials, obsidian.
- `platform/<платформа>/lib.sh` - гард платформы, STEP_ORDER, FINISH_NOTES и хуки
  (preflight, git, herdr, configs, after-unlock, after-steps).
- `platform/fedora/` - Sway, foot, waybar, rofi, mihomo, темы, kanata-раскладка,
  systemd-юниты ssh-agent и git-sync; шаг `base` ставит базовый набор dnf (Brewfile
  шире), docker - сервис и группа, librewolf - конфиги и политики.
- `platform/macos/` - Brewfile (весь софт), aerospace, iTerm2.
- `zshrc`, `zprofile`, `gitconfig`, `psqlrc`, `herdr/`, `omp/`, `keepassxc/` - общие
  конфиги, линкуются или seed-ятся в дом.
- `platform/fedora/scripts/git-sync.sh` - фоновый синк git-репозиториев (пока только
  Fedora: таймер git-sync.timer).

## Ручные шаги после установки

- Fedora: выйти и войти в сессию (zsh, группа docker) и повторить
  `scripts/install.sh projects` (инсталл pi-sandbox); выполнить `sudo grub2-setpassword`
  (пароль GRUB) - после hardening sudo спросит пароль снова; профили LibreWolf создать в
  панели браузера и перезапустить `scripts/install.sh librewolf`; смена подписки VPN -
  `~/credentials/mihomo/subscription-url` + `scripts/install.sh mihomo`.
- Закладки LibreWolf: Ctrl+Shift+O -> Export Bookmarks to HTML в
  `~/credentials/librewolf/bookmarks.<профиль>.html`; на другой машине Import Bookmarks
  from HTML того же файла.
- Панель mihomo: http://127.0.0.1:9090/ui.
- macOS: залогиниться в Happ (TUN-режим, обход локальных сетей); AirPlay-ресивер OFF
  (System Settings -> General -> AirDrop & Handoff); токены агента из
  `~/credentials/agents-credentials/`; токен Grafana для mcp.json - в
  `~/credentials/pi/mcp.json` (раскладка сама); после правки `herdr/config.toml` -
  `herdr server reload-config`.

## Связанные репо

- https://github.com/s3nn1k/nvim - конфиг Neovim (шаг neovim)
- https://github.com/s3nn1k/pi-agent - pi и расширения (шаг projects)
- https://github.com/s3nn1k/pi-sandbox - обёртка pi и bridge herdr (шаг projects)
- https://github.com/s3nn1k/kanata-nova-42 - раскладка (шаг keyboard на Fedora)
- https://github.com/s3nn1k/credentials - git-crypt секреты (шаг credentials)
