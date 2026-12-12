# Omarchy Settings

Единый нативный центр управления **Omarchy** на базе Quickshell + Go (`omarchy-settings-hub`, `omarchy-settings-host`, `omarchy-settings-wm-hyprland`, `omagen`), адаптированный под архитектуру Omarchy (`~/.config/omarchy/shell.json`, Lua-конфиги Hyprland `~/.config/hypr/*.lua`, `omarchy-theme-set`, плагины шелла).

Не висит в фоне (**0 МБ RAM в простое**): запускается по требованию (`Super + ,` или из меню приложений) и полностью выгружается при закрытии окна.

---

## Основные возможности

1. **Темы, Обои, Генератор тем `omagen` и Поиск обоев онлайн (`Themes & Wallpapers`)**:
   - **Галерея тем Omarchy**: переключение встроенных и пользовательских тем (`omarchy-theme-set`), установка тем из Git, удаление пользовательских тем.
   - **Галерея обоев**:
     - Переключатель между обоями текущей темы + `~/Pictures/Wallpapers` (`My & Current Theme Wallpapers`) и всеми обоями всех установленных тем Omarchy (`All Omarchy Themes Wallpapers`).
     - Кнопки быстрого открытия папок `~/Pictures/Wallpapers` и папки текущей темы в файловом менеджере.
   - **Встроенный генератор тем `omagen` ([prettyletto/omagen](https://github.com/prettyletto/omagen))**:
     - Извлекает цветовую палитру из текущих (или любых выбранных) обоев в пространстве **OKLab** с проверкой контрастности **WCAG**.
     - Живое превью всех **6 вариантов палитры** (`BALANCED`, `VIBRANT`, `DEEP`, `CALM`, `MUTE`, `SOURCE`), выбор режима (`DARK`, `LIGHT`, `AUTO`) и цветовой гармонии (`AUTO`, `ANALOGOUS`, `COMPLEMENTARY`, `TRIADIC`, `MONOCHROMATIC`).
     - Генерирует полноценную тему Omarchy в `~/.config/omarchy/themes/omagen-wallpaper` (`colors.toml`, автоподбор темы иконок `Yaru-*` в `icons.theme`, `preview.png`, `backgrounds/`) и применяет её ко всей системе, сохраняя текущие обои и активный бар.
   - **Поиск и скачивание обоев из интернета (Wallhaven API)**:
     - Поиск по ключевым словам и быстрым тегам (`#cyberpunk`, `#anime`, `#minimal`, `#nature`, `#pixel art`, `#city`, `#space`, `#abstract`, `#retro`, `#fantasy`).
     - Фильтрация по топу (`TOPLIST`, `HOT`, `LATEST`, `RELEVANCE`, `RANDOM`) и минимальному разрешению (`1080P+`, `1440P+`, `4K`) с локальным кэшированием превью.
     - Установка в один клик: **APPLY** (скачать в `~/Pictures/Wallpapers` и поставить на рабочий стол), **APPLY + THEME** (скачать, поставить обои и сразу сгенерировать под них тему Omarchy через `omagen`), **SAVE** (сохранить в папку).
   - **Plymouth & ASCII Branding**: выбор экрана загрузки/разблокировки Plymouth и редактирование ASCII-арта скринсейвера.

2. **Настройка бара и док-панели Omarchy (`Bar & Dock`)**:
   - Управление нативным баром Omarchy (`~/.config/omarchy/shell.json`): выбор стиля бара (включая плавающий `Island Bar`), позиция (`Top` / `Bottom`), режим фона (`OPAQUE` / `GLASSY` / `NONE`), автоскрытие, иконка лаунчера, состав и порядок виджетов (`left`, `center`, `right`), ширина разделителей (`omarchy.spacer`), настройки док-панели.

3. **Плагины Omarchy (`Omarchy Plugins`)**:
   - Просмотр установленных плагинов (`~/.config/omarchy/plugins`), включение/отключение виджетов в баре, проверка обновлений, установка новых плагинов из Git-репозиториев и удаление.

4. **Конфиги и сервисы (`Configs & Services`)**:
   - Настройки **Tmux**, **Neovim**, фоновых агентов и пользовательских systemd-юнитов, шрифтов (`omarchy font`), масштаба текста, ночного света (`hyprsunset`), таймеров сна/блокировки (`hypridle`) и Compose-клавиш.

5. **Окна, Обводка, Анимации и Ввод Hyprland (`Desktop`, `Windows`, `Animations`, `Input`, `Keybinds`, `Displays`)**:
   - **Zero-diff оверлей**: в `~/.config/hypr/settings.lua` записываются **только** те параметры, которые пользователь явно изменил относительно базовой конфигурации Omarchy (`~/.local/state/omarchy/omarchy-baseline.json`).
   - Полная поддержка пружинных (`spring:*`, включая `softSpring`) и кривых Безье (`bezier`) анимаций Lua-движка Hyprland.
   - Настройка обводки окон (`Border width`, `Follow the wallpaper` для синхронизации с темой Omarchy или кастомные цвета активной/неактивной рамки и вращающийся градиент).
   - Сохранение нативных настроек курсора (`cursor:hide_on_key_press = true`) и раскладки клавиатуры из `~/.config/hypr/input.lua` и `bindings.lua`.

6. **Оборудование и Система (`Audio`, `Wi-Fi`, `Bluetooth`, `Power`, `GPU`, `Update & System`)**:
   - Управление PipeWire/PulseAudio, NetworkManager (`nmcli`), BlueZ, профилями питания, GPU и обновлениями Omarchy (`omarchy-update`, снимки Limine/Btrfs, USB-инсталлятор).

---

## Установка (Installation)

### 1. Зависимости (Arch Linux / Omarchy)

```bash
sudo pacman -S --needed go jq curl python quickshell
```

### 2. Клонирование и установка

```bash
git clone https://github.com/ilyamaximusaws/omarchy-settings.git
cd omarchy-settings
chmod +x install.sh uninstall.sh
./install.sh
```

Скрипт `install.sh` автоматически:
1. Компилирует из Go-исходников бинарники `omarchy-settings-hub`, `omarchy-settings-host`, `omarchy-settings-wm-hyprland`, `omarchy-settings-shell` и `omagen` в `~/.local/bin/`.
2. Устанавливает QML-интерфейс в `~/.config/quickshell/hub/` и библиотеку управления в `~/.local/share/omarchy-settings/control/`.
3. Устанавливает CLI-инструменты (`omarchy-settings`, `omarchy-control-ctl`, `omarchy-plugins-ctl`, `omarchy-theme-generate`, `omarchy-wallpapers-online`, `omarchy-settings-test`) в `~/.local/bin/`.
4. Устанавливает хуки автоматической синхронизации палитры и шрифтов в `~/.config/omarchy/hooks/{theme-set.d,font-set.d,post-update.d}/` и ярлык приложения в `~/.local/share/applications/omarchy-settings-hub.desktop`.

### 3. Горячая клавиша в Hyprland (`Super + ,`)

Если вы хотите открывать/закрывать настройки по `Super + ,`, добавьте в `~/.config/hypr/bindings.lua`:

```lua
hl.bind("SUPER, comma", "Omarchy Settings", hl.dsp.exec("omarchy-settings"))
```

### 4. Управление аккаунтами (`polkit`-агент)

Вкладка **General → Users** читает аккаунты через `omarchy-settings-host` (без root), а изменения (добавить, роль, права, пароль, лимит, удалить) отправляет через `pkexec omarchy-settings-host users …`. `pkexec` не может показать запрос пароля сам: в сессии должен работать агент polkit, иначе вызов просто висит без окна.

```bash
sudo pacman -S hyprpolkitagent
```

и автозапуск агента (пакет ставит пользовательский unit):

```bash
systemctl --user enable --now hyprpolkitagent
```

Проверить, что агент поднялся: `pgrep -af polkit` должен показать `hyprpolkitagent`, а `timeout 5 pkexec true` завершиться кодом 0 (или спросить пароль), а не висеть.

---

## Использование из терминала (CLI)

### Запуск / переключение окна настроек
```bash
omarchy-settings
```

### Генерация темы Omarchy под текущие (или указанные) обои (`omagen`)
```bash
# Сгенерировать и сразу применить тему под текущие обои (вариант balanced, тёмный режим)
omarchy-theme-generate

# Выбрать вариант палитры (balanced | vibrant | deep | calm | mute | source), режим и гармонию
omarchy-theme-generate --variant vibrant --mode dark --harmony complementary

# Сгенерировать тему по конкретному файлу изображения
omarchy-theme-generate --image ~/Pictures/Wallpapers/my-wallpaper.jpg --variant deep

# Получить JSON-превью всех 6 вариантов палитры без применения
omarchy-theme-generate --preview-json --mode dark
```

### Поиск и установка обоев из интернета (Wallhaven)
```bash
# Поиск обоев (возвращает JSON и кэширует превью)
omarchy-wallpapers-online search --query "cyberpunk" --sorting toplist --atleast 1920x1080 --page 1

# Скачать обои в ~/Pictures/Wallpapers, установить на рабочий стол и сразу сгенерировать тему Omarchy
omarchy-wallpapers-online download --id "9dp3k1" --apply --generate-theme --variant balanced --mode dark
```

### Запуск автоматических тестов (Unit + E2E)
```bash
omarchy-settings-test
```

---

## Удаление (Uninstall)

```bash
./uninstall.sh
```
