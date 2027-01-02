# Образы в CI

Для готовых образов нужен доступ к пакету в GHCR. Учётные данные releases.1c.ru нужны только тому заданию, которое скачивает дистрибутив.

## Подключить проект в GitHub Actions

1. Выберите [пакет организации](https://github.com/orgs/yellow-hammer/packages?repo_name=1c-nest). В **Package settings → Manage Actions access** добавьте репозиторий проекта с ролью **Read**. Она действует на все теги этого пакета.
2. Проверьте в **Settings → Actions → General** правила одобрения запусков из форков. [GitHub предупреждает](https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility#ensuring-workflow-access-to-your-package), что доступ публичного репозитория может распространяться на форки. Проверяйте изменения в workflow и запускаемом коде перед одобрением. Условие `if` в отдельном задании не защищает от изменения самого workflow.
3. Дайте заданию `packages: read`. Передайте `GITHUB_TOKEN` через `container.credentials`. Раннер скачивает образ до первого шага, поэтому `docker login` внутри задания не поможет при ошибке `denied`.

| Проект | Пакет | Применение |
|---|---|---|
| vscode-1c-platform-tools | `platform` | Автономный сервер, OData и тонкий клиент |
| md-sparrow | `platform`, `edt` | Сборка внешних объектов и импорт эталонов в EDT |
| namespace-forest | `platform` | Выгрузка XSD из точной сборки платформы через ibcmd и ibsrv. Для отсутствующих тегов используется yard |
| package-manager-e1c | `vrunner` с суффиксом `-vrunner2` | Сборка расширения и YAxUnit |

### Проверка файловой базы

Сохраните файл как `.github/workflows/onec.yml` в проекте и запустите вручную на доверенной ветке. В примере используется vanessa-runner 3.

```yaml
name: Проверка ИБ
on: workflow_dispatch
permissions:
  contents: read
  packages: read
jobs:
  test:
    runs-on: ubuntu-24.04
    timeout-minutes: 20
    container:
      image: ghcr.io/yellow-hammer/1c-nest/vrunner:8.3.27
      credentials:
        username: ${{ github.actor }}
        password: ${{ secrets.GITHUB_TOKEN }}
      env:
        ONEC_NEST_AS_OWNER: '0'
    defaults:
      run:
        shell: bash
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - run: |
          ibcmd --version
          vrunner --version
          vrunner infobase init --ibcmd --ibconnection /F/tmp/ib
          test -s /tmp/ib/1Cv8.1CD
```

Для vanessa-runner 2 укажите `vrunner:8.3.27-vrunner2`, замените `--version` у vrunner на `version` и `infobase init` на `init-dev`. Для выполнения только команд `ibcmd` достаточно образа `platform`. Для проектов OneScript без платформы подойдёт `ci:2.2.1`. Если нужен Git в клиентском образе, установите его до checkout.

## GitLab CI

В настройках защищённого раннера или в защищённой переменной CI/CD `DOCKER_AUTH_CONFIG` укажите JSON для доступа к `ghcr.io` с правом чтения. Не сохраняйте токен в репозитории. Для Docker executor можно использовать такое задание в `.gitlab-ci.yml`.

```yaml
check-1c:
  image:
    name: ghcr.io/yellow-hammer/1c-nest/vrunner:8.3.27
    entrypoint: [""]
  rules:
    - if: '$CI_COMMIT_REF_PROTECTED == "true"'
  variables:
    ONEC_NEST_AS_OWNER: "0"
  script:
    - vrunner infobase init --ibcmd --ibconnection /F/tmp/ib
    - test -s /tmp/ib/1Cv8.1CD
```

Для Kubernetes есть отдельный [пример Job](deploy/README.md#одноразовая-проверка) с `imagePullSecrets`. В любом CI сохраняйте как артефакты только нужные файлы проекта и отчёты. Не выгружайте рабочую область целиком с дистрибутивами, лицензиями и секретами.

## Сборка и публикация в 1c-nest

[Workflow «Образы»](.github/workflows/images.yml) использует `GITHUB_TOKEN` репозитория и адрес `ghcr.io/<владелец>/<репозиторий>` в нижнем регистре. Для собственной копии разрешите создание приватных пакетов и запись из Actions. Для существующего пакета проверьте право **Write** у репозитория сборки. Создайте секреты Actions `ONEC_LOGIN` и `ONEC_PASSWORD` для загрузки с releases.1c.ru. В Dockerfile они передаются через секреты BuildKit.

| Событие | Действие |
|---|---|
| PR из этого репозитория | Сборка затронутых образов и их проверка без публикации. Для форков и Dependabot остаётся [проверка без дистрибутивов](.github/workflows/check.yml) |
| Изменение рецептов в `main` | Пересборка изменившихся слоёв и зависимых образов с последней успешной сборки по push. Если базу сравнения найти не удалось, собирается весь набор |
| Понедельник, 03:00 UTC | Поиск стабильных сборок линеек из [versions.json](versions.json). При отсутствии образа или устаревшем теге линейки комплект пересобирается |
| Ручной запуск | Публикация только с `publish=true` из `main`. На других ветках выполняются сборка и проверки |

Проверьте, что workflow активен, если расписание долго не запускалось. Сначала можно собрать только инструменты без аккаунта 1С. В следующих двух командах показаны проверка одной линейки и публикация конкретной сборки.

```bash
gh workflow run images.yml --ref main -f platform=- -f edt=- -f tools=true -f publish=false
gh workflow run images.yml --ref main -f platform=8.3.27 -f edt=- -f publish=false
gh workflow run images.yml --ref main -f platform=8.3.27.2490 -f edt=- -f publish=true -f new_only=true
```

Пустое поле `platform` или `edt` означает список из `versions.json`. Дефис отключает соответствующую группу. Разделяйте версии пробелами. Линейка обновляет и полный тег, и короткий. Точная версия обновляет только полный тег. С `new_only=true` пропускаются комплекты, у которых есть все запрошенные теги и совпадают манифесты полной версии и линейки. Если изменился рецепт, для принудительной пересборки оставьте `new_only=false`.

### Выпуск одного образа

Git-тег `nest/<пакет>/<тег образа>` запускает сборку выбранного образа с зависимостями и его тесты. Укажите точную версию. Тег должен указывать на текущую вершину `main`. Планировщик и шаг публикации проверяют это независимо. Выпуск не двигает короткие теги линейки. Дополнительный тег с версией плагина EDT сохраняется. Публикация в Docker Hub подчиняется настройкам репозитория.

```bash
git fetch origin main
tag=nest/jenkins/8.3.27.2490-full
git tag -a "$tag" origin/main -m "Выпуск полного агента Jenkins"
git push origin "refs/tags/$tag"
```

Другие примеры — `nest/vrunner/8.5.4.2145-preview-vnc`, `nest/edt-vrunner/2026.1.3`, `nest/jdk/25` и `nest/sonar-scanner/8.3.27.2490-scanner-12.5.0.4351_8.5.0`. Для ознакомительной платформы нужен суффикс `-preview` после версии. Для проверки пары SonarScanner и платформы без публикации выполните

```bash
gh workflow run images.yml --ref main -f platform=8.3.27.2490 -f sonar_scanner_version=12.5.0.4351_8.5.0 -f publish=false
```

### Docker Hub

По умолчанию Docker Hub выключен. Для форка адрес GHCR строится из владельца и имени самого форка. Чтобы включить зеркало, задайте в своём репозитории переменную Actions `DOCKERHUB_NAMESPACE` (имя пользователя или организации без слешей) и секреты `DOCKERHUB_USERNAME` и `DOCKERHUB_TOKEN` с правами чтения и записи.

Для разового выпуска запустите workflow из `main` с `publish=true` и выберите `dockerhub=public` или `all`. Для постоянного зеркала задайте переменную `DOCKERHUB_MODE`. Значение `inherit` в ручном запуске использует эту переменную, `off` пропускает зеркало на один выпуск. PR, проверочные сборки без публикации и режим `external` в Docker Hub ничего не отправляют.

| Режим | Что уходит в Docker Hub |
|---|---|
| `off` или переменная отсутствует | Только GHCR |
| `public` | `onescript`, `downloader`, `ci` после проверки отсутствия каталогов 1С |
| `all` | Все пакеты. Для остальных образов обязательны приватные репозитории |

Заранее [создайте репозитории](https://docs.docker.com/docker-hub/repos/create/) с нужной видимостью. Например, для `platform` установите **Private**. Перед отправкой закрытых образов workflow загружает пустой маркер и проверяет, что его можно скачать с авторизацией и нельзя анонимно. При ошибке проверка останавливает отправку. В режиме `all` план с `new_only=true` сверяет манифесты обеих площадок. Для заполнения нового зеркала запустите из `main` полную сборку с `tools=true`, `publish=true` и `new_only=false`. Для запуска из Docker Hub задайте `IMAGE_PREFIX=docker.io/<организация>` в Compose или `registry` и `imagePullSecrets` в Helm.

PR не публикуют образы. При `external=true` используется только отдельный реестр. Для выбора OneGet в сборках 8.3 и EDT задайте переменную Actions `ONEC_DOWNLOADER=oneget`.

### Собственный приватный реестр

Обычный выпуск после слияния идёт в GHCR. Для отдельной поставки задайте переменную репозитория `NEST_REGISTRY`, например `registry.example.org:5000/team/onec`, без схемы и завершающего слеша. В секретах Actions укажите `NEST_REGISTRY_USER` и `NEST_REGISTRY_PASSWORD`. Учётной записи нужны чтение и запись. Подготовьте закрытое пространство имён для всех образов.

```bash
gh workflow run images.yml --ref main -f platform=8.3.27 -f edt=- -f external=true -f publish=true
```

Внешний выпуск работает только вручную из `main` без `new_only` и `preview`. Сначала скрипт отправляет в каждое хранилище пустой образ `visibility-check`, проверяет чтение с авторизацией и ожидает явного отказа без неё. При открытом доступе или неопределённом результате отправка рабочих образов прекращается. Проверка выполняется отдельно в каждом задании. Чтобы подключить реестр к стенду, задайте `IMAGE_PREFIX` в Compose или `registry` и `imagePullSecrets` в Helm.

### Проверка ознакомительной версии

Линейка 8.5.4 входит в обычное расписание. Если стабильной сборки ещё нет, публикуются только теги вида `platform:8.5.4.2145-preview`, `platform:8.5.4-preview` и `vrunner:8.5.4-preview-vnc`. Когда появится стабильная сборка, она получит приоритет даже перед более новой бетой.

При ручном запуске `preview=true` добавляет к доступным выпускам платформы ознакомительные версии из каталога 1С. Укажите полную версию или линейку. Для линейки выбирается старшая доступная сборка. Проверка не публикует образы, параметры `publish=true` и `new_only=true` с ней несовместимы. Если оставить поле EDT пустым, проверка ограничится платформой.

```bash
gh workflow run images.yml --ref main -f platform=8.5.4 -f edt=- -f preview=true -f publish=false
```

Для локальной проверки передайте `ONEC_PREVIEW=true` в загрузчик и скрипт сборки. Точный номер, которого нет в каталоге, не заменяется другой сборкой. Если у вас сохранился дистрибутив, задайте `DISTR`, как в [руководстве по сборке](README.md#сборка).

В `onec-download` на ответ HTTP от сервера 1С отводится 300 секунд (`YARD_RELEASES_TIMEOUT`), на одну попытку запуска загрузчика — 1800 секунд (`YARD_TIMEOUT`).

```bash
version=$(docker run --rm -e ONEC_LOGIN -e ONEC_PASSWORD -e ONEC_PREVIEW=true \
  1c-nest/downloader latest platform 8.5.4)
ONEC_PREVIEW=true bash scripts/build.sh platform "$version"
```

### Передача загрузчика между заданиями

План собирает `downloader` один раз, до обращения к дистрибутивам 1С. Временный артефакт этого запуска содержит только образ на базе OneScript с yard и контрольную сумму. Его можно скачать в течение суток. Архивов платформы, EDT и ключей там нет. При перезапуске спустя сутки выберите полный повторный запуск, чтобы получить свежий артефакт.

### Какие образы пересобираются

- Группа `tools` собирает OneScript, загрузчик, CI, gitsync, JDK 17, 21 и 25, s6-overlay, mcp-http, Jenkins для OneScript и PostgreSQL. Если доступен секрет Actions `DEV1C_EXECUTOR_API_KEY`, добавляется 1С:Исполнитель. Неверный ключ завершает задание с ошибкой. Для сборки локально без ключа см. [TOOLS.md](TOOLS.md).
- С версией платформы связаны сервер, Apache, оба клиента, gitsync с платформой, noVNC, XFCE, RAC GUI, справка BSL для Sonar, все варианты vanessa-runner, test-utils и Jenkins с клиентом. В полной сборке линейки 8.3.27 [тест стенда](tests/stack.sh) создаёт ИБ, проверяет повторную регистрацию, таблицы PostgreSQL и ответ Apache.
- С версией EDT связаны edt-vrunner, Coverage41C и Jenkins с EDT и покрытием. Для 2025.2 с 2025.2.3 и 2026.1 добавляются оба MCP. Графический вариант EDT включает плагин Disable Editing. Для плагинов публикуются также теги с версией из `plugins.lock`. Планировщик проверяет, что манифесты обычного и дополнительного тегов совпадают. Условия выпуска тегов проверяет [tests/plan.sh](tests/plan.sh).
- Теги gitsync с платформой и без неё входят в один приватный пакет. Слои Jenkins во всех вариантах публикуются в одном пакете. Доступ Read к этому пакету включает теги с платформой и EDT.

Проверки выполняются отдельно в каждом задании перед отправкой его образов. [Скрипт публикации](scripts/publish.sh) сначала отправляет в пакет с ПО 1С пустой образ `visibility-check` и проверяет анонимный доступ. Только ответы 401 и 403 разрешают отправку образов с 1С. В `onescript`, `downloader` и `ci` скрипт проверяет отсутствие каталогов дистрибутива и установленной 1С. Видимость пакетов скрипт не меняет.

## Проверить локально

Нужны Bash, Docker с BuildKit, Git, jq, Python 3.9+, GNU Make и GNU coreutils. Для контроля плана и проверки дисплея учётная запись 1С не нужна.

```bash
bash tests/plan.sh
python3 -B tests/catalog.py | docker run --rm -i ghcr.io/yannh/kubeconform:v0.7.0 -strict -summary
bash tests/display/run.sh
bash tests/helm.sh
bash scripts/build.sh tools > /tmp/onec-tools.txt
bash tests/smoke.sh /tmp/onec-tools.txt
docker compose --profile '*' config --quiet
kubectl kustomize deploy/kubernetes
```

Для проверки платформы или EDT передайте в `tests/smoke.sh` файл с тегами, которые напечатал [скрипт сборки](scripts/build.sh). Для примеров сборки из своего дистрибутива см. [README](README.md#сборка).

В полном прогоне Docker проверяет варианты всех версий. Временные кластеры kind проверяют по основному тегу каждого пакета из [каталога](deploy/README.md#отдельный-компонент). Используются группы инструментов, платформы 8.3.27 и EDT 2026.1. Для инструментов локальный запуск — `IMAGE_PREFIX=1c-nest bash tests/kind.sh tools /tmp/onec-tools.txt`. Понадобятся Linux, kind, kubectl и Helm.
