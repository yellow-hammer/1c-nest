# Запуск 1С

Примеры рассчитаны на Linux amd64, Docker Compose v2 или Kubernetes с динамической выдачей томов. Выполняйте команды из корня репозитория. При локальной сборке вместо GHCR укажите `IMAGE_PREFIX=1c-nest` и полную `ONEC_VERSION`, совпадающую с тегом собранных образов.

## Отдельный компонент

Для запуска из корня репозитория нужен Python 3.9+ без сторонних библиотек. Параметры запуска указывайте перед именем образа. Всё после имени передаётся программе внутри контейнера. Без аргументов инструменты показывают версию, справку или проверяют установку. Службы запускаются до остановки.

```bash
python3 scripts/nest.py list
python3 scripts/nest.py docker ci yard --version
python3 scripts/nest.py docker --tag 8.5.4-preview platform ibcmd --version
python3 scripts/nest.py docker --workspace "$PWD" vrunner infobase init --ibcmd --ibconnection /F/workspace/ib
python3 scripts/nest.py docker --secret ./private/vnc --port 6080 client-xfce
```

Для CI используйте те же команды после входа в реестр. Код завершения Docker передаётся задаче CI. Секреты передавайте через `--env ./private/ci.env` или `--secret <файл>`. Файл пароля должен читаться пользователем контейнера. Публикация порта ограничена адресом 127.0.0.1.

```bash
python3 scripts/nest.py kube --name check-ib vrunner infobase init --ibcmd --ibconnection /F/tmp/ib | kubectl create -f -
kubectl wait --for=condition=complete --timeout=5m job/check-ib
kubectl logs job/check-ib
kubectl delete job/check-ib

kubectl create secret generic vnc --from-file=password=./private/vnc
python3 scripts/nest.py kube --secret vnc client-vnc | kubectl create -f -
kubectl wait --for=condition=Ready --timeout=3m pod/client-vnc
kubectl port-forward pod/client-vnc 6080:6080
# После работы
kubectl delete pod/client-vnc
```

| Параметр | Docker и CI | Kubernetes |
|---|---|---|
| `--prefix` или `IMAGE_PREFIX` | `ghcr.io/<владелец>/<репозиторий>` или `docker.io/<владелец>` | То же, включая второй контейнер MCP |
| `--tag`, `--local` | Точный тег, запрет pull | Точный тег, образ уже загружен на узел |
| `--workspace` | Каталог проекта | Имя PVC для `/workspace` |
| `--env`, `--secret` | Файл окружения, отдельный файл пароля | Secret для `envFrom`, отдельный Secret с ключом `password` |
| `--pull-secret` | Используется `docker login` | Имя секрета реестра, по умолчанию `ghcr`. Для открытых образов передайте `--pull-secret ''` |

Команда `kube` выводит JSON. Для CLI это Job без повторного запуска, для службы — отдельный Pod с проверкой готовности. Временный Pod не создаёт Service или хранилище для базы. Для постоянного стенда используйте Helm ниже. Для `server32` нужна поддержка i386 ядром узла amd64. Локальный `elementscript` можно запустить с `--prefix 1c-nest --local elementscript` после собственной сборки. Его нет в списке публикуемых пакетов.

### MCP в Kubernetes

В Pod с `edt-mcp` или `edt-codepilot` автоматически добавляется `mcp-http`. Выбор `mcp-http` тоже запускает пару с DitriX. Прокси принимает Bearer-токен из Secret, обращается к EDT через Unix-сокет и слушает порт 8766. Внутренний порт 8765 привязан к loopback. Установите ограничения доступа к Pod в кластере и используйте туннель для удалённого подключения.

```bash
kubectl create secret generic mcp --from-file=password=./private/mcp-token
python3 scripts/nest.py kube --secret mcp edt-codepilot | kubectl create -f -
kubectl wait --for=condition=Ready --timeout=8m pod/edt-codepilot
kubectl port-forward pod/edt-codepilot 8766:8766
```

Адрес клиента — `http://127.0.0.1:8766/mcp`. Для Docker команда `docker edt-mcp` в `nest.py` использует stdio и изоляцию сети, а `docker --secret ./private/mcp-token mcp-http` запускает [пару Compose](compose.mcp.yaml). Старый DitriX для EDT 2025.2 требует изоляции сети Docker. [Подготовка токена и настройка клиента](../TOOLS.md).

## Docker Compose

```bash
docker compose up -d --wait
docker compose exec cluster rac cluster list localhost:1545
docker compose --profile storage up -d --wait
docker compose exec storage ss -ltn
```

По умолчанию запускается агент кластера с RAS. Кластер доступен по имени `cluster` из сети проекта. В профиле `storage` сервер хранилища доступен по адресу `tcp://storage:1542`. У каждого сервиса свой том. Для своего сервера СУБД и лицензий нужны отдельные настройки. Для пустого локального стенда есть профиль `stack`. Кластер сообщает клиентам своё имя. При подключении извне обеспечьте разрешение имени и доступ к портам агента, менеджера и рабочих процессов.

| Служба | Настройки образа server |
|---|---|
| `ragent` | `RAGENT_PORT=1540`, `RAGENT_REGPORT=1541`, `RAGENT_RANGE=1560:1591` |
| `ras` | `RAS_PORT=1545`, для запуска только агента задайте `none` и замените проверку готовности |
| `crserver` | `CRSERVER_PORT=1542` |

### Отдельный RAS, технологический журнал и NetHASP

Чтобы вынести RAS из агента кластера, добавьте [compose.ras.yaml](compose.ras.yaml). При этом встроенный RAS выключен, сервисы `init` и `admin` обращаются к `ras:1545`. Порт хоста привязан к loopback, его номер меняется через `RAS_HOST_PORT`.

```bash
docker compose -f compose.yaml -f deploy/compose.ras.yaml up -d --wait
docker compose -f compose.yaml -f deploy/compose.ras.yaml exec ras rac cluster list localhost:1545
```

[compose.config.yaml](compose.config.yaml) подключает [logcfg.xml](config/logcfg.xml) к кластеру, а [nethasp.ini](config/nethasp.ini.example) к кластеру, автономному серверу, рабочему столу и runner. Шаблон NetHASP обращается к локальному адресу на UDP 475 без широковещательного поиска. При необходимости укажите свой менеджер лицензий в копии файла.

```bash
install -d -m 700 private
cp -n deploy/config/nethasp.ini.example private/nethasp.ini
# Укажите адрес в NH_SERVER_ADDR перед запуском
NETHASP_INI=./private/nethasp.ini docker compose -f compose.yaml -f deploy/compose.config.yaml up -d --wait
```

В журнале сохраняются события `EXCP`, `CONN` и `CLSTR` за 24 часа в `/home/usr1cv8/.1cv8/techlog` на томе кластера. Ограничьте доступ к тому, так как события могут включать данные сеансов. Свой файл задайте в `LOGCFG_XML`. Оба дополнения Compose можно использовать одновременно.

### Рабочий стол XFCE

Для полноценного рабочего стола используйте [compose.xfce.yaml](compose.xfce.yaml). Файл пароля VNC обязателен. Укажите абсолютный путь в `VNC_PASSWORD_FILE`.

```bash
docker compose -f compose.yaml -f deploy/compose.xfce.yaml --profile desktop up -d --wait desktop
```

Откройте [noVNC](http://127.0.0.1:6080/). В меню «Офис» доступны обычный и тонкий клиенты. `s6-overlay` следит за Xvfb, XFCE, x11vnc и websockify. Службы работают от UID 999. Настройки сохраняются в отдельном томе `xfce-home`, файлы проекта в томе `desktop`. Для своих служб можно наследоваться от `s6-overlay:3.2.3.2` и добавить исполняемый `/etc/services.d/<имя>/run`.

### Серверные режимы

Для 32-битного кластера, сервера хранилища и инициализации PostgreSQL задайте `ONEC_SERVER_PACKAGE=server32` и `ONEC_SERVER_PLATFORM=linux/386`. Нужна поддержка 32-битных приложений в ядре хоста. При проверке `ibcmd` из 32-битной поставки зависал при создании файловой базы. Поэтому `ibcmd` и `ibsrv` поставляются в `server` и `platform` для amd64.

Для отдельной файловой базы запустите `docker compose up -d --wait standalone`. При первом запуске `ibcmd` создаёт базу в томе `standalone`. Сервис `ibsrv` открывает [порт 8314](http://127.0.0.1:8314/) только на локальном интерфейсе хоста. Номер порта задаёт `ONEC_STANDALONE_PORT`. Этот сервис использует 64-битный образ `server` той же версии, в том числе рядом с 32-битным кластером.

Для запуска одной команды с проектом не обязательно поднимать кластер. В `PROJECT_DIR` укажите абсолютный путь к проекту. Для vanessa-runner 2 задайте `RUNNER_SUFFIX=-vrunner2`.

```bash
PROJECT_DIR="$PWD" docker compose run --rm runner --version
PROJECT_DIR="$PWD" docker compose run --rm runner infobase init --ibcmd --ibconnection /F/workspace/build/ib
```

Для рабочего стола нужен файл с непустым паролем, доступный пользователю контейнера с UID 999. Переменная `VNC_PASSWORD_FILE` для Compose задаёт путь к файлу на хосте. Без неё используется `.vnc-password` в корне проекта. Файл не попадает в Git. Ограничьте доступ к файлу средствами своей ОС.

```bash
VNC_PASSWORD_FILE=/path/to/password docker compose --profile desktop up -d --wait
```

Откройте [рабочий стол](http://127.0.0.1:6080/). При старте контейнера откроется окно выбора базы 1С. В Compose задайте `ONEC_VNC_APP=1cv8c` для тонкого клиента или `ONEC_VNC_APP=xterm` для терминала. В Helm настройка называется `desktop.app`. В `client-vnc` закрытие приложения останавливает контейнер. В XFCE рабочий стол остаётся доступен. Явная команда вроде `1c-nest-display 1cv8 DESIGNER /F/workspace/ib` заменяет автозапуск в `client-vnc`. Другой локальный порт задаётся через `NOVNC_PORT`. Отдельный порт 5900 снаружи не требуется. Чтобы остановить все профили, сохранив данные, выполните `docker compose --profile '*' down`.

### Стенд с PostgreSQL и Apache

Нужны Compose 2.20.2 или новее и доступ к образам в GHCR. Для нового стенда создайте отдельный каталог секретов вне репозитория. В примере доступ к каталогу имеет только владелец, внутри контейнеров пароль читают процессы с UID 999.

```bash
install -d -m 0700 "$HOME/.config/onec-nest"
export POSTGRES_PASSWORD_FILE="$HOME/.config/onec-nest/pg"
if [ ! -e "$POSTGRES_PASSWORD_FILE" ]; then
  (umask 077; openssl rand -hex 24 > "$POSTGRES_PASSWORD_FILE")
  chmod 0444 "$POSTGRES_PASSWORD_FILE"
fi
docker compose --profile stack up -d --wait --wait-timeout 300
docker compose --profile stack exec cluster rac cluster list localhost:1545
docker compose --profile stack exec postgres psql -d demo -c '\dt'
curl -fsS http://127.0.0.1:8080/health
```

Профиль `stack` запускает один кластер, PostgreSQL для 1С и задание `init`. Оно регистрирует базу `demo` через RAC и создаёт БД. Повторный запуск оставляет существующую ИБ без изменений. После успеха доступен [веб-клиент](http://127.0.0.1:8080/base/). Для работы с базой нужна лицензия. Проверка `/health` показывает доступность Apache. Имя ИБ меняет `ONEC_IB`, имя базы PostgreSQL задаёт `ONEC_DB`.

Профиль предназначен для изолированного стенда с чистыми томами. Пароль администратора PostgreSQL используется при первичной инициализации и регистрации ИБ. Замена файла не меняет пароль в существующей БД. Для рабочего контура используйте отдельную учётную запись БД и настройте защищённый доступ к кластеру. Порт 5432 на хост не публикуется. Команда `docker compose --profile '*' down` сохраняет данные.

| Профиль | Назначение |
|---|---|
| `db` | Запустить PostgreSQL без регистрации ИБ |
| `web` | Подключить Apache к существующей ИБ по `ONEC_CLUSTER` и `ONEC_IB` |
| `storage-web` | Открыть хранилище по адресу `http://127.0.0.1:8081/repo/repo.1ccr/<имя>` |
| `admin` | Монитор RAC через noVNC на [6081](http://127.0.0.1:6081/). Нужен `VNC_PASSWORD_FILE`, как для `desktop` |

Для HTTP-сервисов и OData подготовьте собственный `default.vrd` с базовым путём `/base`. Его можно подключить к `web` через дополнительный файл Compose. Укажите разрешённые сервисы в дескрипторе. Не включайте строку с учётными данными в Git.

```yaml
services:
  web:
    environment:
      ONEC_VRD_FILE: /config/default.vrd
    volumes:
      - ./private/default.vrd:/config/default.vrd:ro
```

### Две публикации Apache

Выполните `ONEC_WEB_MODE=dual docker compose --profile stack up -d --wait`. Один Apache обслуживает веб-клиент на `/client/` и вторую публикацию на `/api/`. Без этого режима остаётся `/base/`. Обе публикации по умолчанию обращаются к `ONEC_IB`. Для другой базы задайте `ONEC_API_IB`.

Чтобы ограничить набор сервисов, подключите отдельные VRD с соответствующими путями `base="/client"` и `base="/api"`. Имя пути само по себе не отключает веб-клиент и не создаёт HTTP-сервисы в конфигурации. Файлы с учётными данными храните вне Git.

```yaml
services:
  web:
    environment:
      ONEC_WEB_MODE: dual
      ONEC_VRD_FILE: /config/client.vrd
      ONEC_API_VRD_FILE: /config/api.vrd
    volumes:
      - ./private/client.vrd:/config/client.vrd:ro
      - ./private/api.vrd:/config/api.vrd:ro
```

Для Helm включите `web.enabled=true,web.mode=dual`. Отдельную базу задаёт `web.apiInfobase`, имена двух Secret с ключом `default.vrd` задают `web.vrdSecret` и `web.apiVrdSecret`.

## Helm

[Чарт](helm/1c-nest) по умолчанию ставит только сервер 1С и headless Service. Включайте [компоненты](helm/1c-nest/values.yaml) по необходимости. Подготовьте существующий Secret `ghcr` по инструкции ниже. Для PostgreSQL нужен Secret со значением `password`, для рабочего стола нужен другой Secret с таким же именем поля.

```bash
kubectl create secret generic onec-db --from-file=password="$POSTGRES_PASSWORD_FILE"
helm upgrade --install demo deploy/helm/1c-nest --wait --timeout 12m \
  --set postgres.enabled=true,postgres.existingSecret=onec-db \
  --set bootstrap.enabled=true,web.enabled=true,storage.enabled=true
helm test demo --logs
kubectl port-forward svc/demo-onec-web 8080:8080
```

Команда `helm test demo --logs` проверяет RAC, доступность веб-сервера (если включён) и создание файловой базы. Журнал остаётся в завершённом Pod до следующего теста. Для очистки выполните `kubectl delete pod demo-onec-test`.

В CI [интеграционный тест](../tests/kind.sh) устанавливает и обновляет чарт в одноразовом кластере kind. Он проверяет сохранность данных в PostgreSQL, веб-публикацию 1С и noVNC. Чтобы повторить на Linux с Docker, kind, kubectl и Helm, соберите локальные образы `tools` и `platform` и выполните `IMAGE_PREFIX=1c-nest ONEC_VERSION=8.3.27.2490 bash tests/kind.sh`. Укажите точную версию своей сборки. Тест использует отдельный kubeconfig и удаляет свой кластер при выходе.

Для подстановки существующей базы отключите `bootstrap.enabled` и укажите `bootstrap.infobase`. Для внешнего сервера можно отключить `cluster.enabled` и указать `web.externalCluster`. Секрет `web.vrdSecret` принимает файл с ключом `default.vrd`. Для лицензий используйте `cluster.licenseSecret`. Для монитора укажите `desktop.enabled=true,desktop.admin=true,desktop.existingSecret=onec-vnc` и выполните `kubectl port-forward deploy/demo-onec-desktop 6080:6080`. Входящие соединения к рабочему столу запрещает NetworkPolicy, если её поддерживает сетевой плагин. Используйте выделенный namespace, ограничьте доступ к RAS и PostgreSQL. Удаление релиза сохраняет PVC StatefulSet. Чарт рассчитан на одну реплику каждой службы.

## Kubernetes

Выберите нужные контекст и namespace. Подготовьте в этом namespace Secret `ghcr` типа `kubernetes.io/dockerconfigjson` с правом чтения приватных пакетов. Для рабочего стола дополнительно нужен Secret `onec-vnc` с ключом `password`. Пример использует готовые файлы, значение пароля не попадает в аргументы команд.

```bash
kubectl config current-context
kubectl create secret generic ghcr --type=kubernetes.io/dockerconfigjson \
  --from-file=.dockerconfigjson=/path/to/ghcr-only-config.json
kubectl create secret generic onec-vnc --from-file=password=/path/to/password
```

В файле для GHCR должны быть только учётные данные этого реестра. Конфигурация Docker Desktop со ссылкой на локальный менеджер паролей на узле Kubernetes не работает.

### Кластер

```bash
kubectl kustomize deploy/kubernetes
kubectl apply -k deploy/kubernetes
kubectl rollout status statefulset/onec
kubectl exec onec-0 -- rac cluster list localhost:1545
```

[StatefulSet](kubernetes/cluster.yaml) рассчитан на одну реплику. Имя Pod и headless Service совпадает, поэтому клиенты в том же namespace разрешают имя `onec-0` напрямую. Оставьте доступными TCP 1540, 1541 и 1560–1591 от клиентов, 1545 только от администраторов. Ограничьте доступ сетевой политикой кластера. Данные агента хранятся на PVC. Для перехода на проверенную сборку измените `newTag` в [kustomization.yaml](kubernetes/kustomization.yaml). До обновления сохраните данные кластера и резервные копии баз.

### Рабочий стол

```bash
kubectl apply -f deploy/kubernetes/desktop.yaml
kubectl rollout status deployment/onec-desktop
kubectl port-forward deployment/onec-desktop 6080:6080
```

Откройте [noVNC](http://127.0.0.1:6080/). [Deployment](kubernetes/desktop.yaml) не создаёт публичный Service. Запрет входящих соединений через NetworkPolicy требует поддержки в сетевом плагине. Рабочий каталог временный. Для хранения проекта подключите свой том в `/workspace`.

### Одноразовая проверка

```bash
job=$(kubectl create -f deploy/kubernetes/job.yaml -o name)
kubectl wait --for=condition=complete --timeout=10m "$job"
kubectl logs "$job"
```

[Job](kubernetes/job.yaml) создаёт временную файловую ИБ через vanessa-runner и ibcmd. В своё задание передайте аргументы vrunner через `args`, а исходники и каталог результатов подключите через `volumeMounts`. Укажите точный тег вместо линейки, если нужен повторяемый результат. Для разовой проверки файловой ИБ не нужны StatefulSet и рабочий стол.
