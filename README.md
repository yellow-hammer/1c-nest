# 1c-nest

Образы 1С для Linux x86-64 и отдельный сервер для Linux i386. Один и тот же образ можно запустить из 1C: Platform Tools, в CI и в Kubernetes. Для сборки нужен Docker с BuildKit.

[Выбрать образ](#образы) · [Стенд с PostgreSQL и Apache](deploy/README.md#стенд-с-postgresql-и-apache) · [Инструменты и MCP](TOOLS.md) · [Настроить 1CPT](#1c-platform-tools) · [Запустить Compose и Kubernetes](deploy/README.md) · [Подключить CI](CI.md) · [Собрать у себя](#сборка)

## Быстрый старт

Образы с платформой и 1C:EDT хранятся в приватных пакетах организации. Если у вас есть доступ, войдите в GHCR с токеном GitHub с правом `read:packages`. Для сборки из своего дистрибутива доступ к пакетам организации не нужен.

```bash
docker login ghcr.io -u <логин-GitHub>
docker run --rm ghcr.io/yellow-hammer/1c-nest/platform:8.3.27 ibcmd --version
docker run --rm ghcr.io/yellow-hammer/1c-nest/vrunner:8.3.27 --version
```

Эта команда создаёт файловую базу в каталоге `build/ib` текущего проекта.

```bash
docker run --rm -v "$PWD:/workspace" ghcr.io/yellow-hammer/1c-nest/vrunner:8.3.27 \
  infobase init --ibcmd --ibconnection /F/workspace/build/ib
```

## Образы

Команда `python3 scripts/nest.py list` показывает все пакеты с тегами и типом запуска в Kubernetes. [Запуск отдельного компонента в Docker, CI или Kubernetes](deploy/README.md#отдельный-компонент) использует один каталог.

В [матрице CI](versions.json) платформы 8.3.20–8.3.27, 8.5.1 и 8.5.4, а также EDT 2023.3, 2024.2, 2025.2 и 2026.1. Пока в 8.5.4 доступны только ознакомительные сборки, их теги содержат `-preview`. Стабильный выпуск получает обычные теги. В образы входят все языки выбранной поставки. Состав можно ограничить при сборке.

Для [одновременной публикации в GHCR и Docker Hub](CI.md#docker-hub) включите зеркалирование. Образы 1С требуют приватных репозиториев на обеих площадках.

В таблице опущен префикс `ghcr.io/yellow-hammer/1c-nest/`. Для платформы и EDT выбирайте конкретную сборку (например, `8.3.27.2490`) или линейку (`8.3.27`). При сборке линейки загрузчик выбирает новейшую стабильную версию. Для воспроизводимой сборки фиксируйте образ по digest.

Для [ручной проверки ознакомительной платформы](CI.md#проверка-ознакомительной-версии) есть параметр `preview`. Такие запуски не обновляют пакеты организации.

| Образ | Назначение | Рецепт и основа |
|---|---|---|
| `onescript:2.2.1`, `onescript:1.9.4` | oscript и opm | [onescript](onescript/Dockerfile) поверх Ubuntu 22.04 или своего образа |
| `downloader:latest` | yard 1.14.0, OneGet с поддержкой CAS и команда `onec-download` | [downloader](downloader/Dockerfile) поверх OneScript 2 |
| `ci:2.2.1` | OneScript, yard, gitsync 3.9.2, Git, SSH, jq, Python 3 | [ci](ci/Dockerfile) поверх загрузчика |
| `server:8.3.27` | ragent, ras, rac, crserver, ibcmd, ibsrv, webinst и модули веб-сервера | [server](server/Dockerfile) без клиента |
| `platform:8.3.27` | Конфигуратор, толстый и тонкий клиенты, ibcmd, ibsrv, сервер, Xvfb | [client](client/Dockerfile) |
| `client-vnc:8.3.27` | Автозапуск 1С, тонкого клиента или терминала в VNC и noVNC | [vnc](vnc/Dockerfile) поверх platform |
| `vrunner:8.3.27`, `vrunner:8.3.27-vnc` | vanessa-runner 3.2.0, OneScript 2.2.1, Vanessa-ADD | [vrunner](vrunner/Dockerfile) поверх platform или client-vnc с OneScript |
| `vrunner:8.3.27-vrunner2`, `vrunner:8.3.27-vrunner2-vnc` | vanessa-runner 2.6.2, OneScript 1.9.4, Vanessa-ADD | тот же рецепт с другими версиями |
| `edt:2026.1` | 1C:EDT в режиме командной строки, Java 17 | [edt](edt/Dockerfile) |

### Дополнительные образы

| Образ | Когда нужен |
|---|---|
| [jdk:17 и jdk:21](jdk/Dockerfile), [jdk:25](sonar-scanner/Dockerfile) | OpenJDK с компилятором для сборочных агентов. Для JDK 25 используется Eclipse Temurin |
| [gitsync:3.9.2 и gitsync:8.3.27](ci/Dockerfile) | Отдельная команда синхронизации, с платформой по тегу 1С |
| [s6-overlay:3.2.3.2](s6-overlay/Dockerfile) | Базовый образ с s6 для собственных служб |
| [client-xfce:8.3.27](deploy/compose.xfce.yaml) | XFCE, клиент 1С, VNC и noVNC с перезапуском служб через s6 |
| [mcp-http:1](deploy/compose.mcp.yaml) | Вход по HTTP для EDT-MCP и CodePilot1C с обязательным Bearer-токеном |
| [server32:8.3.27](server/Dockerfile) | 32-битный кластер, RAS и хранилище. Нужна поддержка `linux/386`. Для `ibcmd` и `ibsrv` используйте `server` той же версии |
| [oscript-utils:2.2.1](test-utils/Dockerfile) | OneScript, yard, gitsync, vanessa-runner, ADD, Packman, Deployka и Vanessa Automation без платформы |
| [postgres:17.11](postgres/Dockerfile) | PostgreSQL для 1С из пакетов Postgres Professional, UTF-8, русский и английский языки |
| [web:8.3.27](web/Dockerfile) | Apache 2.4 с модулем 1С. Публикация базы по `/base/` или хранилища по `/repo/repo.1ccr/` |
| [thin-client:8.3.27](client/Dockerfile) | Отдельная установка тонкого клиента для серверной базы или веб-сервера |
| [rac-gui:8.3.27](rac-gui/gui.py) | Администрирование через RAS в браузере. По умолчанию доступен просмотр, изменения требуют подтверждения |
| [test-utils:8.3.27](test-utils/Dockerfile) | vanessa-runner 3, ADD, Packman, Deployka, Vanessa Automation, VNC, снимки экрана, xdotool, ImageMagick, Pandoc и Git LFS |
| [sonar-scanner:8.3.27](sonar-scanner/Dockerfile) | SonarScanner CLI на JDK 25 со справкой BSL из выбранной версии платформы |
| [executor:3.0.2.2](executor/Dockerfile) | 1С:Исполнитель, отдельный ключ developer.1c.ru или локальный архив |
| [edt-desktop:2026.1](edt-desktop/Dockerfile) | Графическая EDT с плагином Disable Editing, VNC и noVNC |
| [edt-vrunner:2026.1](edt-vrunner/Dockerfile) | EDT CLI, OneScript 2 и vanessa-runner 3 |
| [coverage:2026.1](coverage/Dockerfile) | Coverage41C 2.8.0, Java 21, отладочные библиотеки EDT |
| [edt-mcp:2026.1](edt-mcp/Dockerfile), [edt-codepilot:2026.1](edt-mcp/plugins.lock) | Два раздельных MCP-сервера для EDT 2025.2 (с 2025.2.3) и 2026.1. Подключение по stdio или через [HTTP](TOOLS.md#http-для-mcp) |
| [jenkins](jenkins/Dockerfile) | Входящий агент для Kubernetes и Swarm-клиент. Теги `2.2.1`, `8.3.27-vrunner`, `8.3.27-full`, `2026.1-edt` и их варианты с суффиксом `-s6` для Swarm |

В [примерах запуска](TOOLS.md) показаны анализ кода, отладка, MCP и Jenkins. Для кластера, сервера хранилища, PostgreSQL, Apache и рабочего стола доступен [Helm-чарт](deploy/helm/1c-nest).

`platform` сохраняет имя исходного пакета. В каталоге `client` лежит его рецепт. В образах платформы `ONEC_VERSION` содержит полную версию, `/opt/1cv8/current` указывает на каталог программ. В старых тегах версии утилит могут отличаться от таблицы.

Начиная с 8.5 в серверный и клиентский образы входит OpenJDK 17 без графических компонентов. Он нужен для [полнотекстового поиска второй версии](https://dl04.1c.ru/content/Platform/8_5_1_1150/1cv8upd_8_5_1_1150.htm). Перед публикацией в обоих образах проверяется запуск автономного сервера `ibsrv` с временной файловой базой и ответ по HTTP.

## 1C: Platform Tools

Для профиля `autumn-properties.json` выберите vanessa-runner 3. Для `env.json` укажите `8.3.27-vrunner2`. Если нужно видеть окно в браузере, добавьте к тегу `-vnc`. В этом примере VS Code передаёт переменную `VNC_PASSWORD` из своего окружения в контейнер.

```json
{
  "1c-platform-tools.docker.enabled": true,
  "1c-platform-tools.docker.image": "ghcr.io/yellow-hammer/1c-nest/vrunner:8.3.27-vnc",
  "1c-platform-tools.docker.runArgs": ["-p", "127.0.0.1:6080:6080", "-e", "VNC_PASSWORD"]
}
```

Откройте [noVNC](http://127.0.0.1:6080/) после запуска Предприятия или Конфигуратора в контейнере. Если запрошенная платформа установлена локально, расширение открывает окно на этой машине. В контейнере один и тот же порт нельзя занять двумя окнами. Пакетные действия и шаги пайплайна используют Xvfb, проброс портов им не нужен. Если работаете со старым тегом, для браузера может потребоваться также `"-p", "127.0.0.1:5900:5900"`.

Для Windows 11 с WSLg вместо портов можно указать `["-v", "/run/desktop/mnt/host/wslg/.X11-unix:/tmp/.X11-unix", "-e", "DISPLAY=:0"]`. Для Linux с разрешённым доступом к X11 подойдут `["-e", "DISPLAY", "-v", "/tmp/.X11-unix:/tmp/.X11-unix"]`.

### Прямой вызов

```bash
docker run --rm -v "$PWD:/workspace" ghcr.io/yellow-hammer/1c-nest/platform:8.3.27 \
  1c-nest-display 1cv8 DESIGNER /F/workspace/build/ib /DumpConfigToFiles /workspace/src
docker run --rm -v "$PWD:/workspace" ghcr.io/yellow-hammer/1c-nest/edt:2026.1 \
  -data /tmp/ws -timeout 600 -command platform-versions
```

Обёртка `1c-nest-display` запускает команду с дисплеем и правами владельца рабочего каталога. В образе vrunner она вызывается автоматически. Чтобы процесс оставался жив до закрытия клиента, запускайте контейнер с `docker run -d` и без `--no-wait` у vrunner.

| Настройка | Поведение |
|---|---|
| `DISPLAY` | Использовать внешний X-сервер |
| `ONEC_NEST_SCREEN` | Размер Xvfb, по умолчанию `1920x1080x24` |
| `ONEC_NEST_DISPLAY=none` | Не поднимать Xvfb |
| `ONEC_NEST_AS_OWNER=0` | Сохранить пользователя шага CI при запуске vrunner и EDT |
| `VNC_PASSWORD_FILE` | Путь к файлу пароля в контейнере. Приоритет выше `VNC_PASSWORD`. Отсутствующий или пустой файл останавливает запуск |
| `VNC_PASSWORD` | Пароль из окружения. Без обоих параметров при прямом запуске VNC работает без пароля |
| `NOVNC_PORT`, `VNC_PORT` | HTTP и WebSocket на 6080, клиент VNC на 5900 |

Для VNC используйте локальный адрес или защищённый туннель. Для клиента и Конфигуратора подготовьте лицензию. Файл сетевого ключа подключается в `/opt/1cv8/conf/nethasp.ini`, каталог программных лицензий в `/var/1C/licenses`. Учитывайте привязку лицензии к машине при пересоздании контейнера. В клиентском образе установлено `DisableUnsafeActionProtection=.*`. Запускайте только доверенный код и подключайте только нужные каталоги.

## Сборка

[Makefile](Makefile) вызывает те же сценарии, что и CI. `make` показывает цели. Для отдельного образа он соберёт и необходимые базовые образы.

```bash
make check
# Сервер (кластер и хранилище), два клиента и Apache. По умолчанию ONEC_VERSION или 8.3.27.2490.
make all VERSION=8.3.27.2490
make jenkins-full VERSION=8.3.27.2490
make sonar-scanner VERSION=8.3.27.2490 SONAR_SCANNER_VERSION=12.5.0.4351_8.5.0
make server VERSION=8.3.27.2342 DISTR="$PWD/distr"
make client-vnc sonar-scanner VERSION=8.3.27.2342 ONEC_DOWNLOADER=oneget
make edt VERSION=2026.1.3
```

Для загрузки из сети экспортируйте `ONEC_LOGIN` и `ONEC_PASSWORD` в окружение. По умолчанию работает yard. Для точных сборок платформы 8.3 (x64 и i386) и EDT можно выбрать [OneGet с поддержкой CAS](https://github.com/Dumsik/oneget/commit/59257524328aeaec219204b473633ea23989ff8d) через `ONEC_DOWNLOADER=oneget`. Каталог версий и платформа 8.5 используют yard. Каталог `DISTR` имеет приоритет над обоими загрузчиками.

Команды выполняются из корня репозитория в Bash. По умолчанию теги локальные, без префикса GHCR. В Git Bash на Windows для аргументов с путями контейнера используйте `export MSYS_NO_PATHCONV=1`.

```bash
bash scripts/build.sh tools
docker run --rm -v "$PWD:/workspace" -w /workspace 1c-nest/onescript:2.2.1 oscript main.os
docker run --rm 1c-nest/ci:2.2.1 gitsync --version
```

Если `ONEC_LOGIN` и `ONEC_PASSWORD` уже заданы в окружении, загрузчик может искать и скачивать дистрибутивы с releases.1c.ru. При сборке учётные данные передаются в BuildKit как секреты.

```bash
docker run --rm -e ONEC_LOGIN -e ONEC_PASSWORD 1c-nest/downloader latest platform 8.3.27
docker run --rm -e ONEC_LOGIN -e ONEC_PASSWORD -v "$PWD/distr:/distr" \
  1c-nest/downloader platform 8.3.27.2490 /distr
DISTR="$PWD/distr" bash scripts/build.sh platform 8.3.27.2490
bash scripts/build.sh edt 2026.1.3
```

С готовым дистрибутивом укажите `DISTR` и для EDT. Для платформы нужен `setup-full-<версия>-x86_64.run`, для EDT распакованный офлайн-дистрибутив с `1ce-installer-cli`. Чтобы собрать сервер с веб-модулем, добавьте `CHANGED=server`. Для одного образа сервера соберите `server/Dockerfile` напрямую. Для своего реестра задайте `IMAGE_PREFIX`. Скрипт печатает теги в stdout, журнал сборки в stderr.

### Windows

Нужны Git for Windows и Docker Desktop в режиме Linux. Скрипты запускают те же рецепты через Git Bash. Они принимают переменные окружения, в том числе `ONEC_LOGIN` и `ONEC_PASSWORD`.

```powershell
.\build.cmd tools
.\scripts\build.ps1 platform 8.3.27.2490 -Distribution 'C:\1C distr\x64' -Languages 'ru,de,fr'
.\build.cmd server32 8.3.27.2490 -Distribution "C:\1C distr\x86"
.\scripts\build.ps1 edt 2025.2.6
```

Для `server32` укажите каталог с `setup-full-<версия>-i386.run`. При сборке `platform` через yard для 8.3.27 загружаются обе архитектуры. С локальным `DISTR` запустите `server32` отдельно. Для кластера, инициализации базы и хранилища в Compose задайте `ONEC_SERVER_PACKAGE=server32` и `ONEC_SERVER_PLATFORM=linux/386`.

### Как собрать свой набор

`ONEC_LANGUAGES=all` выбирает языки из справки установщика. Чтобы ограничить набор, передайте коды компонентов через запятую. Английский встроен. Для дополнительных пакетов `test-utils` укажите имена через пробел. Те же значения принимают переменные репозитория в Actions.

```bash
ONEC_LANGUAGES=ru,de,fr TEST_UTILS_EXTRA_PACKAGES="tree rsync" bash scripts/build.sh platform 8.3.27.2490
bash scripts/build.sh server32 8.3.27.2490
```


Для замены основы клиента, VNC и vanessa-runner передайте `BASE_IMAGE`. В этом примере из локального дистрибутива собирается клиент с noVNC и vanessa-runner.

```bash
docker build --build-context distr=./distr --build-arg ONEC_VERSION=8.3.27.2490 -t local/platform client
docker build --build-arg BASE_IMAGE=local/platform -t local/desktop vnc
docker build --build-arg BASE_IMAGE=local/desktop -t local/desktop-os onescript
docker build --build-arg BASE_IMAGE=local/desktop-os -t local/vrunner vrunner
docker run --rm local/vrunner --version
```

Для второй версии передайте слою OneScript `--build-arg ONESCRIPT_VERSION=1.9.4`, слою vrunner `--build-arg VRUNNER_VERSION=2.6.2`. Для готового образа загрузчика укажите `--build-arg DOWNLOADER_IMAGE=1c-nest/downloader` и `--secret id=ONEC_LOGIN --secret id=ONEC_PASSWORD` вместо `--build-context distr=…`.

Рецепты распространяются по [лицензии MIT](LICENSE). Она не распространяется на дистрибутивы 1С. Не публикуйте образы с файлами 1С в открытом доступе.
