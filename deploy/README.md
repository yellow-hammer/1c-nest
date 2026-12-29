# Запуск 1С

Примеры рассчитаны на Linux amd64, Docker Compose v2 или Kubernetes с динамической выдачей томов. Выполняйте команды из корня репозитория. При локальной сборке вместо GHCR укажите `IMAGE_PREFIX=1c-nest` и полную `ONEC_VERSION`, совпадающую с тегом собранных образов.

## Docker Compose

```bash
docker compose up -d --wait
docker compose exec cluster rac cluster list localhost:1545
docker compose --profile storage up -d --wait
docker compose exec storage ss -ltn
```

По умолчанию запускается агент кластера с RAS. Кластер доступен по имени `cluster` из сети проекта. В профиле `storage` сервер хранилища доступен по адресу `tcp://storage:1542`. У каждого сервиса свой том. Внешняя СУБД, лицензии и регистрация информационных баз настраиваются отдельно. Кластер сообщает клиентам своё имя. При подключении извне обеспечьте разрешение имени и доступ к портам агента, менеджера и рабочих процессов.

| Служба | Настройки образа server |
|---|---|
| `ragent` | `RAGENT_PORT=1540`, `RAGENT_REGPORT=1541`, `RAGENT_RANGE=1560:1591` |
| `ras` | `RAS_PORT=1545`, для запуска только агента задайте `none` и замените проверку готовности |
| `crserver` | `CRSERVER_PORT=1542` |

Для запуска одной команды с проектом не обязательно поднимать кластер. В `PROJECT_DIR` укажите абсолютный путь к проекту. Для vanessa-runner 2 задайте `RUNNER_SUFFIX=-vrunner2`.

```bash
PROJECT_DIR="$PWD" docker compose run --rm runner --version
PROJECT_DIR="$PWD" docker compose run --rm runner infobase init --ibcmd --ibconnection /F/workspace/build/ib
```

Для рабочего стола нужен файл с непустым паролем, доступный пользователю контейнера с UID 999. Переменная `VNC_PASSWORD_FILE` для Compose задаёт путь к файлу на хосте. Без неё используется `.vnc-password` в корне проекта. Файл не попадает в Git. Ограничьте доступ к файлу средствами своей ОС.

```bash
VNC_PASSWORD_FILE=/path/to/password docker compose --profile desktop up -d --wait
```

Откройте [рабочий стол](http://127.0.0.1:6080/). В терминале можно запустить `1cv8 DESIGNER` или `1cv8c ENTERPRISE` с параметрами подключения. Закрытие терминала завершает работу контейнера. Другой локальный порт задаётся через `NOVNC_PORT`. Отдельный порт 5900 снаружи не требуется. Чтобы остановить все профили, сохранив данные, выполните `docker compose --profile '*' down`.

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
