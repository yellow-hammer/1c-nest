#!/bin/bash
# Интеграционный тест, использует только временные ресурсы собственного Compose-проекта.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ONEC_VERSION:?Точная версия платформы}" "${IMAGE_PREFIX:?Префикс образов}"
tmp=$(mktemp -d)
export POSTGRES_PASSWORD_FILE="$tmp/password" ONEC_HTTP_PORT=0 ONEC_STANDALONE_PORT=0
export ONEC_IB=demo ONEC_DB=demo ONEC_CLUSTER=cluster PG_VERSION=17.11
project="nest-ci-$(cat /proc/sys/kernel/random/uuid)"
stack=(docker compose --project-name "$project" -f compose.yaml)
endpoint=cluster
if [[ ${SEPARATE_RAS:-0} == 1 ]]; then
	export RAS_HOST_PORT=0
	export ONEC_WEB_MODE=dual
	stack+=(-f deploy/compose.ras.yaml -f deploy/compose.config.yaml)
	endpoint=ras
fi
stack+=(--profile stack --profile standalone)
# shellcheck disable=SC2329
cleanup() {
	"${stack[@]}" down -v --timeout 15
	rm -f "$POSTGRES_PASSWORD_FILE"
	rmdir "$tmp"
}
trap cleanup EXIT
# Контейнеры работают под UID 999. На хосте файл находится в закрытом каталоге.
cat /proc/sys/kernel/random/uuid >"$POSTGRES_PASSWORD_FILE"
chmod 0444 "$POSTGRES_PASSWORD_FILE"
if ! "${stack[@]}" up -d --pull never --wait --wait-timeout 300; then
	"${stack[@]}" logs --tail 20
	exit 1
fi
"${stack[@]}" run --rm --no-deps init | grep -F 'уже зарегистрирована'
# Проверяем доступ к ibsrv из другого контейнера и повторный запуск с существующей базой.
"${stack[@]}" exec -T web curl -sS -m 15 -o /dev/null -w 'HTTP ibsrv %{http_code}\n' http://standalone:8314/
"${stack[@]}" up -d --no-deps --force-recreate --wait --wait-timeout 180 standalone
"${stack[@]}" exec -T web curl -sS -m 15 -o /dev/null -w 'HTTP ibsrv после перезапуска %{http_code}\n' http://standalone:8314/
if [[ $endpoint == ras ]]; then
	"${stack[@]}" exec -T cluster sh -ec '
		test -s /opt/1cv8/conf/nethasp.ini && test -s /opt/1cv8/conf/logcfg.xml
		! ss -H -ltn "sport = :1545" | grep -q .'
	"${stack[@]}" exec -T ras rac cluster list localhost:1545 | grep '^cluster '
fi
ras=$("${stack[@]}" ps -q "$endpoint")
docker run --rm -i --network "container:$ras" --entrypoint python3 "$IMAGE_PREFIX/rac-gui:$ONEC_VERSION" - <tests/rac.py
tables=$("${stack[@]}" exec -T postgres psql -d demo -Atc "select count(*) from pg_tables where schemaname='public'")
((tables > 0))
echo "В базе demo таблиц: $tables"
"${stack[@]}" exec -T web curl -fsS http://127.0.0.1:8080/health
# Apache должен обработать запрос модулем 1С и не отдать XML-дескриптор как файл.
# shellcheck disable=SC2016 # переменные раскрываются в контейнере
"${stack[@]}" exec -T web sh -ec '
	paths=base
	if [ "$ONEC_WEB_MODE" = dual ]; then paths="client api"; fi
	for path in $paths; do
		code=$(curl -sS -m 90 -o /tmp/page -w "%{http_code}" "http://127.0.0.1:8080/$path/")
		echo "HTTP /$path/ $code"
		case "$code" in 200|30[1278]|401) ;; *) exit 1 ;; esac
		if grep -q "virtual-resource-system" /tmp/page; then exit 1; fi
	done'
