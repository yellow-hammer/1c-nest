# Инструменты разработчика

Для команд ниже используйте Bash и свой каталог проекта. Авторизация в GHCR описана в [README](README.md).

```bash
repo=ghcr.io/yellow-hammer/1c-nest
```

## Клиент и автотесты

Образ `thin-client` ставит компонент `client_thin` из дистрибутива платформы. Он работает с серверной базой или веб-публикацией. Для файловой базы, Конфигуратора и разработки нужен `platform`. Пример для локального сеанса Linux с разрешённым доступом к X11 и для изолированного снимка экрана:

```bash
docker run --rm -e DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix \
  "$repo/thin-client:8.3.27" ENTERPRISE /WS "https://example.org/base/"
docker run --rm -v "$PWD:/workspace" -e ONEC_NEST_VNC=0 \
  "$repo/test-utils:8.3.27" nircmd savescreenshot /workspace/screen.png
```

`test-utils` запускает команду через `1c-nest-display`. Можно передать `vrunner`, `xdotool`, `scrot` или собственный сценарий. Для наблюдения задайте `VNC_PASSWORD_FILE` и публикуйте порт 6080 только на loopback. У `rac-gui` тот же способ подключения. В `oscript-utils` и `test-utils` доступны Packman 0.8.0, Deployka 0.7.1 и Vanessa Automation 1.2.43.55. Переменная `VANESSA_AUTOMATION` содержит путь к основной обработке. Для запуска самой обработки нужны платформа и лицензия.

### Консоль RAC

По умолчанию доступен просмотр. Чтобы разрешить изменения, запустите `RAC_ALLOW_CHANGES=1 docker compose --profile admin up -d` с настроенным `VNC_PASSWORD_FILE`. Откройте [монитор](http://127.0.0.1:6081/). В Helm для этого предусмотрены `desktop.admin=true` и `desktop.allowChanges=true` при включённом рабочем столе.

Выберите кластер и раздел. Кнопка «Вход» задаёт учётные данные агента, кластера и базы на время сеанса. Доступны создание и подключение баз, запрет входов и регламентных заданий, управление сеансами, соединениями, рабочими серверами и администраторами. Выберите строку перед изменением. Каждую операцию нужно подтвердить. Отключение базы снимает регистрацию, файлы СУБД сохраняются.

В разделе «Другие команды» можно изменить правила, профили, ограничения и счётчики. Кнопка справки показывает параметры из поставки платформы. Помните, что RAC принимает пароли в аргументах процесса. Ограничьте доступ к контейнеру и используйте защищённый туннель к noVNC.

## Исполнитель и Элемент Скрипт

Для сборки Исполнителя используйте секрет `DEV1C_EXECUTOR_API_KEY` из личного кабинета [разработчика 1С](https://developer.1c.ru/). Для запуска готового образа ключ не требуется.

```bash
bash scripts/build.sh executor 3.0.2.2
docker run --rm -v "$PWD:/workspace" 1c-nest/executor:3.0.2.2 --help
```

Локальный вариант без обращения к API рассчитан на Linux x86-64. Положите скачанный ZIP в `distr/executor.zip` и выполните `EXECUTOR_DISTR="$PWD/distr" bash scripts/build.sh executor 3.0.2.2`. Для отдельного продукта «1С:Предприятие.Элемент Скрипт» используйте команду `bash scripts/build.sh elementscript 10.0.4` и токен именно этого продукта. Это отдельная локальная сборка. Секрет должен передаваться только через BuildKit.

## EDT и анализ кода

Для выбора сканера независимо от версии платформы задайте `SONAR_SCANNER_VERSION` из [тегов SonarSource](https://hub.docker.com/r/sonarsource/sonar-scanner-cli/tags). Например, `make sonar-scanner VERSION=8.3.27.2490 SONAR_SCANNER_VERSION=12.5.0.4351_8.5.0` создаёт `1c-nest/sonar-scanner:8.3.27.2490-scanner-12.5.0.4351_8.5.0`. Без параметра сохраняются сканер `12.1.0.3233_8.0.1` и привычный тег платформы. Для этих двух версий зафиксирован digest. Остальные числовые теги берутся из репозитория SonarSource. В обоих вариантах JDK 25 и справка BSL берутся отдельно.

В теге `edt-vrunner` и `coverage` указана версия EDT. Для SonarScanner выбирается версия платформы, из которой берутся файлы справки `shcntx` и `shlang`.

```bash
docker run --rm "$repo/edt-vrunner:2026.1" --version
docker run --rm --entrypoint 1cedtcli "$repo/edt-vrunner:2026.1" -version
docker run --rm -v "$PWD:/workspace" "$repo/coverage:2026.1" start \
  -i DefAlias -u http://dbgs:1550 -s /workspace/src -o /workspace/coverage.xml
docker run --rm -v "$PWD:/usr/src" -e SONAR_HOST_URL -e SONAR_TOKEN \
  "$repo/sonar-scanner:8.3.27" -Dsonar.projectKey=example
```

Укажите доступный из контейнера адрес `dbgs` или подключите контейнер к сети сервера отладки. Запускайте [Coverage41C](https://github.com/1c-syntax/Coverage41C) до тестов и останавливайте командой `stop` для той же базы и адреса. Для анализа BSL нужен SonarQube с соответствующим плагином. Для задания с графикой и платформой выбирайте `vrunner`, для проекта EDT подходит `edt-vrunner` без локальной платформы.

## Рабочий стол EDT

```bash
docker run --rm -p 127.0.0.1:6080:6080 -v "$VNC_PASSWORD_FILE:/run/vnc:ro" \
  -e VNC_PASSWORD_FILE=/run/vnc -v edt-workspace:/workspace "$repo/edt-desktop:2026.1"
```

Подключитесь к [noVNC](http://127.0.0.1:6080/). Файл пароля должен читаться UID 10001. [Disable Editing](https://github.com/Pravets/edt-editing) установлен только в графическом варианте. Настройте правила запрета редактирования в проекте. Обычная командная строка EDT и серверы MCP остаются независимыми.

## MCP для EDT

Выберите [EDT-MCP](https://github.com/DitriXNew/EDT-MCP) или [CodePilot1C](https://github.com/ondysss/codepilot1c-edt). Каждый плагин установлен в свой образ. При запуске сервер поднимает EDT в Xvfb. Клиент отправляет JSON-RPC через стандартные потоки процесса Docker. Порт 8765 используется только внутри контейнера. Для соединения по stdio запустите Docker с `-i`, без `-t`, и с `--network none`. Увеличьте ожидание запуска клиента до шести минут для холодного старта EDT.

```json
{
  "mcpServers": {
    "edt": {
      "command": "docker",
      "args": [
        "run", "--rm", "-i", "--network", "none",
        "-v", "nest-edt-workspace:/workspace",
        "ghcr.io/yellow-hammer/1c-nest/edt-mcp:2026.1"
      ]
    }
  }
}
```

Для CodePilot замените имя образа на `edt-codepilot` и выделите другой том. Каталог `/workspace` должен разрешать запись UID 10001. Подключайте только рабочую копию доверенного проекта. Каталог с исходниками сам по себе не регистрирует проект в EDT. Для предварительного импорта используйте тот же том с `1cedtcli -data /workspace`. Два экземпляра EDT не должны одновременно открывать один workspace.

```bash
docker run --rm --network none "$repo/edt-mcp:2026.1" --check
docker run --rm --network none "$repo/edt-codepilot:2026.1" --check
```

### HTTP для MCP

[Стенд Compose](deploy/compose.mcp.yaml) запускает EDT без сетевых интерфейсов, кроме loopback. Сервис `mcp-http` принимает запросы на `http://127.0.0.1:8765/mcp` и передаёт их через Unix-сокет. Поддерживаются клиенты MCP без заголовка `Origin`. Для удалённого доступа используйте защищённый туннель или TLS на входе.

Выполните из корня проекта. Ключ хранится в закрытом каталоге. Внутри контейнеров файл читает UID 10001.

```bash
install -d -m 700 private
if [ ! -e private/mcp-token ]; then
  openssl rand -hex 32 >private/mcp-token
  chmod 0444 private/mcp-token
fi
docker compose -f deploy/compose.mcp.yaml up -d --wait
```

Передайте содержимое `private/mcp-token` клиенту в заголовке `Authorization: Bearer <токен>` без перевода строки. Без токена или с неверным токеном сервер отвечает HTTP 401. После замены секрета пересоздайте оба контейнера. Переменная `MCP_TOKEN_FILE` принимает абсолютный путь к другому файлу.

Для второго экземпляра с CodePilot используйте отдельное имя проекта, порт и том данных.

```bash
MCP_IMAGE=edt-codepilot EDT_TAG=2026.1.3_0.1.7.20260621-1006 MCP_PORT=8766 \
  docker compose -p nest-codepilot -f deploy/compose.mcp.yaml up -d --wait
```

- `MCP_WORKSPACE` задаёт путь к каталогу проекта или остаётся по умолчанию именованным томом. Каталог должен быть доступен UID 10001 на запись.
- `EDT_JAVA_XMX=4g` ограничивает кучу JVM. Изменять её можно и в режиме stdio.
- При запуске без Compose для CodePilot можно указать `EDT_CODEPILOT_BEARERTOKEN_FILE` или `EDT_CODEPILOT_BEARERTOKEN`. Для HTTP задайте один токен в обоих контейнерах. Значение из файла имеет приоритет. Допустимы от 20 символов из букв ASCII, цифр и `._~+/=-`. Для stdio CodePilot генерирует случайный токен, если секрет не задан. В журналы токен не выводится.

### Версии плагинов

К тегу EDT можно добавить версию плагина через `_`, например `edt-mcp:2025.2.6_1.24.5`, `edt-mcp:2026.1.3_2.18.1`, `edt-desktop:2026.1.3_0.6.1`. Для короткого тега действует та же схема. Версии и SHA-256 зафиксированы для [MCP](edt-mcp/plugins.lock) и [Disable Editing](edt-desktop/plugins.lock).

## Отдельные инструменты

```bash
docker run --rm "$repo/gitsync:3.9.2" --version
docker run --rm -v "$PWD:/workspace" "$repo/gitsync:8.3.27" --help
docker run --rm -v "$PWD:/workspace" "$repo/jdk:21" javac -version
```

Тег gitsync по версии платформы включает Конфигуратор, OneScript и Xvfb. Для операций с хранилищем подготовьте лицензию и подключите рабочую копию Git. У образов JDK 17 и 21 настроены `JAVA_HOME` и `PATH`.

## Jenkins

| Тег | Состав |
|---|---|
| `jenkins:2.2.1` | OneScript, yard, gitsync, Git LFS |
| `jenkins:8.3.27-vrunner` | Платформа, Xvfb и vanessa-runner |
| `jenkins:8.3.27-full` | Платформа, OneScript, vanessa-runner, Packman, Deployka, Vanessa Automation, Xvfb, noVNC и Coverage41C |
| `jenkins:2026.1-edt` | EDT, vanessa-runner, Coverage41C и библиотеки отладчика |

Для автоматического перезапуска клиента Swarm добавьте к любому из тегов `-s6`. Например, `jenkins:8.3.27-full-s6` запускает `/init` от root, служба с помощью `s6-setuidgid` запускает агент от UID 10001. Передайте `JENKINS_URL`, `JENKINS_USER` и файл `JENKINS_SECRET_FILE`. Агенты без этого суффикса сохраняют прежний запуск.

Для полного агента выполните `make jenkins-full VERSION=8.3.27.2490`. Из EDT нужны лишь библиотеки отладчика. Сборка ищет `edt:2026.1.3` в вашем реестре, при отсутствии использует установщик. Локально можно указать `EDT_IMAGE` или каталог `EDT_DISTR` с распакованным дистрибутивом. В общей сборке платформы полный агент включается через `BUILD_JENKINS_FULL=true`, в Actions он включён. Для наблюдения за тестами передайте `ONEC_NEST_VNC=1` и `VNC_PASSWORD_FILE` с файлом из Secret, доступным UID 10001. Пробросьте 6080 на localhost. По умолчанию порт закрыт.

В Kubernetes используйте [шаблон Pod](deploy/jenkins/pod.yaml) с контейнером `jnlp`. Входящему агенту нужны `JENKINS_URL`, `JENKINS_AGENT_NAME` и `JENKINS_SECRET` либо файл `JENKINS_SECRET_FILE`. Запуск с WebSocket выполняет команда `inbound -webSocket`.

Для Swarm подключите [Swarm plugin](https://github.com/jenkinsci/swarm-plugin), подготовьте внешний Docker Secret `jenkins` с API-токеном пользователя агента, укажите `JENKINS_URL` и `JENKINS_USER` в окружении. Для развёртывания используйте `docker stack deploy --with-registry-auth -c deploy/jenkins/swarm.yaml onec`. Используйте отдельную учётную запись с правом чтения образов. Контейнеры работают под UID 10001, доступ к сокету Docker не требуется.
