# dotfiles

Персональные конфиги Fedora Sway и macOS из одного репо: общая часть в корне,
платформенные конфиги в `platform/<платформа>/`.

## Установка

Предусловия: Fedora Sway (внутри сессии Sway) или macOS; сеть. git при первом запуске
поставит Command Line Tools.

```bash
git clone https://github.com/s3nn1k/dotfiles.git ~/dotfiles
~/dotfiles/scripts/install.sh           # все шаги; список: --list; один шаг: install.sh <шаг>
~/dotfiles/scripts/unlock-gitcrypt.sh   # ключ credentials; раскладка секретов и права - сами
```

Платформа берётся из `DOTFILES_PLATFORM`, иначе по uname. Повторный запуск идемпотентен.
Ручные действия после установки печатает установщик в конце прогона.

Fedora - шаг configs переключает login-шелл на zsh и спросит пароль учётной записи (chsh).

## Переезд со старого репо

Fedora со старым `~/dotfiles-fedora` (mac уже переехал): перед первым запуском сними
ссылки в старый каталог - сначала просмотри, затем удали; дальше - `scripts/install.sh`.

```bash
find ~ -name .git -prune -o -type l -lname "$HOME/dotfiles-fedora/*" -print
find ~ -name .git -prune -o -type l -lname "$HOME/dotfiles-fedora/*" -exec rm -- {} +
```

Реальный файл на месте ссылки перенеси вручную.

## Структура

- `scripts/` - `install.sh` (диспетчер шагов), `unlock-gitcrypt.sh` (секреты).
- `install/` - общие хелперы и общие шаги: конфиги, git, herdr, keepassxc, neovim,
  projects (pi, репозитории, песочница), credentials, obsidian.
- `platform/<платформа>/` - порядок шагов, хуки и платформенные шаги; Fedora добавляет
  mihomo, hardening, темы, docker, LibreWolf, чистку пакетов, git-sync.
- Корень - общие конфиги: `zshrc`, `zprofile`, `gitconfig`, `psqlrc`, `herdr/`, `omp/`,
  `keepassxc/`.
