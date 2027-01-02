#!/bin/bash
# Проверка собранных образов перед публикацией. Лицензия 1С не нужна.
#   smoke.sh <файл со списком образов от build.sh>
# Загрузчик ищет сборки на releases.1c.ru, если заданы ONEC_LOGIN и ONEC_PASSWORD.
# shellcheck disable=SC2016 # команды для контейнера раскрываются в нём
set -uo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=scripts/compat.sh
source "$root/scripts/compat.sh"
list=${1:?файл со списком образов}
failed=0
runs=0

pass() {
	echo "✓ $1"
}

fail() {
	echo "✗ $1"
	[ -n "${2:-}" ] && printf '%s\n' "$2" | tail -40 | sed 's/^/    /'
	failed=1
}

# $1 - название, $2 - ожидаемый фрагмент вывода (регулярное выражение), дальше docker run
expect() {
	local name=$1 pattern=$2 out container rc=0
	shift 2
	runs=$((runs + 1))
	container="1c-nest-smoke-$$-$runs"
	out=$(timeout 1800 docker run --rm --name "$container" "$@" 2>&1) || rc=$?
	docker rm -f "$container" >/dev/null 2>&1
	if [ "$rc" = 0 ] && grep -qiE "$pattern" <<<"$out"; then
		pass "$name"
	else
		fail "$name" "$out"
	fi
}

# Служба в контейнере: $1 - название, $2 - ожидаемый фрагмент вывода, $3 - команда проверки,
# которая повторяется в контейнере до успеха; дальше docker run -d
serves() {
	local name=$1 pattern=$2 probe=$3 out container rc=0
	shift 3
	runs=$((runs + 1))
	container="1c-nest-smoke-$$-$runs"
	if ! docker run -d --name "$container" "$@" >/dev/null; then
		fail "$name"
		return
	fi
	out=$(timeout 300 docker exec "$container" sh -c "for i in \$(seq 1 60); do $probe && exit 0; sleep 2; done; exit 1" 2>&1) || rc=$?
	if [ "$rc" = 0 ] && grep -qiE "$pattern" <<<"$out"; then
		pass "$name"
	else
		fail "$name" "$out
--- docker logs
$(docker logs "$container" 2>&1)"
	fi
	docker rm -f "$container" >/dev/null 2>&1
}

onescript() {
	local image=$1 version=${1##*:}
	expect "$image: версия" "^${version//./\\.}" "$image" oscript -version
	expect "$image: кириллица" '^1$' "$image" sh -c \
		'printf "А = 1 / 0;\n" >/tmp/e.os; oscript /tmp/e.os 2>&1 | grep -c "Ошибка в строке"'
	expect "$image: opm" '^[0-9]+\.[0-9]+\.[0-9]+$' "$image" opm --version
}

downloader() {
	local image=$1
	expect "$image: справка" 'onec-download latest' "$image" help
	expect "$image: OneGet" 'oneget version 0\.6\.3-cas' --entrypoint oneget "$image" --version
	if [ -n "${ONEC_LOGIN:-}" ] && [ -n "${ONEC_PASSWORD:-}" ]; then
		expect "$image: последняя сборка 8.3.27" '^8\.3\.27\.[0-9]+$' -e ONEC_LOGIN -e ONEC_PASSWORD \
			"$image" latest platform 8.3.27
		expect "$image: OneGet распаковал платформу" 'oneget ok' -e ONEC_LOGIN -e ONEC_PASSWORD \
			-e ONEC_DOWNLOADER=oneget --entrypoint bash "$image" -ec '
			version=$(onec-download latest platform 8.3.27)
			onec-download platform "$version" /distr
			echo "oneget ok"'
	fi
}

cluster() {
	local image=$1
	serves "$image: ragent и ras" '^cluster +:' 'rac cluster list localhost:1545' "$image"
	serves "$image: crserver" ':1542 ' 'ss -ltn | grep ":1542 "' "$image" crserver
}

server() {
	local image=$1 version=$2
	expect "$image: ibcmd --version" "${version//./\\.}" "$image" ibcmd --version
	cluster "$image"
	standalone "$image"
}

# ibsrv есть и в серверном, и в клиентском образах. Проверяем реальный запуск,
# так как ldd не видит зависимостей процессов, которые сервер запускает сам.
standalone() {
	local image=$1
	expect "$image: ibsrv отвечает по HTTP" '^[2-4][0-9][0-9]$' "$image" bash -c '
		ulimit -c 0
		ibcmd infobase create --db-path=/tmp/ib >/dev/null || exit 1
		ibsrv --db-path=/tmp/ib --data=/tmp/data --port=8314 >/tmp/ibsrv.log 2>&1 &
		pid=$!
		for i in $(seq 1 60); do
			kill -0 "$pid" 2>/dev/null || break
			code=$(curl --max-time 3 -s -o /dev/null -w "%{http_code}" http://127.0.0.1:8314/) && [[ $code == [2-4]?? ]] && { echo "$code"; exit 0; }
			sleep 1
		done
		cat /tmp/ibsrv.log; exit 1'
}

client() {
	local image=$1 version=$2
	expect "$image: ibcmd --version" "${version//./\\.}" "$image" ibcmd --version
	standalone "$image"
	expect "$image: ibcmd: файловая база" 'ok$' "$image" bash -c \
		'ibcmd infobase create --db-path=/tmp/ib >/dev/null && test -f /tmp/ib/1Cv8.1CD && echo ok'
	# Без лицензии конфигуратор доходит до её проверки: значит, клиентские библиотеки на месте
	expect "$image: конфигуратор под Xvfb" 'лиценз|licen' -w /tmp "$image" bash -c '
		ibcmd infobase create --db-path=/tmp/ib >/dev/null || exit 1
		timeout 300 1c-nest-display 1cv8 DESIGNER /F/tmp/ib /DisableStartupDialogs /DisableStartupMessages /Out /tmp/out.log
		echo "код: $?"; cat /tmp/out.log'
}

novnc() {
	local image=$1
	expect "$image: noVNC" '^200$' --entrypoint /usr/local/bin/1c-nest-display "$image" bash -c '
		for i in $(seq 1 50); do
			code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:6080/) && [ "$code" = 200 ] && { echo 200; exit 0; }
			sleep 0.2
		done
		exit 1'
}

client_vnc() {
	local image=$1
	novnc "$image"
	serves "$image: автозапуск 1С в noVNC" '^client ok$' \
		'pgrep -x 1cv8 && curl -fsS -o /dev/null http://127.0.0.1:6080/vnc.html && echo "client ok"' --network none "$image"
	serves "$image: выбор терминала" '^terminal ok$' \
		'pgrep -x xterm && echo "terminal ok"' -e ONEC_VNC_APP=xterm "$image"
	# Запуск конфигуратора с окном заканчивается, когда он закрылся
	expect "$image: запуск конфигуратора завершается вместе с ним" 'запуск завершился' -w /tmp "$image" bash -c '
		ibcmd infobase create --db-path=/tmp/ib >/dev/null || exit 1
		timeout 180 1c-nest-display 1cv8 DESIGNER /F/tmp/ib /DisableStartupDialogs /DisableStartupMessages /Out /tmp/out.log
		rc=$?
		echo "код $rc"
		[ "$rc" != 124 ] && echo "запуск завершился"'
}

vrunner() {
	local image=$1 tag=${1##*:}
	case $tag in
	*-vrunner2*)
		expect "$image: версия" '^2\.' "$image" version
		expect "$image: база конфигуратором" 'ok$' --entrypoint /bin/sh "$image" -c \
			'vrunner init-dev --ibconnection /F/tmp/ib && test -f /tmp/ib/1Cv8.1CD && echo ok'
		expect "$image: база через ibcmd" 'ok$' --entrypoint /bin/sh "$image" -c \
			'vrunner init-dev --ibcmd --ibconnection /F/tmp/ib && test -f /tmp/ib/1Cv8.1CD && echo ok'
		;;
	*)
		expect "$image: версия" '^3\.' "$image" --version
		expect "$image: база конфигуратором" 'ok$' --entrypoint /bin/sh "$image" -c \
			'vrunner infobase init --ibconnection /F/tmp/ib && test -f /tmp/ib/1Cv8.1CD && echo ok'
		expect "$image: база через ibcmd" 'ok$' --entrypoint /bin/sh "$image" -c \
			'vrunner infobase init --ibcmd --ibconnection /F/tmp/ib && test -f /tmp/ib/1Cv8.1CD && echo ok'
		;;
	esac
	case $tag in
	*-vnc)
		novnc "$image"
		case $tag in
		*-vrunner2*) ;;
		*)
			expect "$image: запуск конфигуратора завершается вместе с ним" 'запуск завершился' \
				--entrypoint /bin/bash "$image" -c '
				vrunner infobase init --ibcmd --ibconnection /F/tmp/ib >/dev/null || exit 1
				timeout 180 vrunner run designer --ibconnection /F/tmp/ib
				rc=$?
				echo "код $rc"
				[ "$rc" != 124 ] && echo "запуск завершился"'
			;;
		esac
		;;
	esac
}

edt() {
	local image=$1 version=$2
	# До 2025.1 вместо номера версии печатается заготовка, строка Build есть всегда
	expect "$image: 1cedtcli -version" "^${version//./\\.}|^Build: " "$image" -version
	local pattern='8\.3\.27'
	if [[ $version == 2023.* ]]; then pattern='8\.3\.23'; fi
	expect "$image: версии платформы" "$pattern" "$image" -data /tmp/ws -timeout 600 -command platform-versions
	expect "$image: импорт и экспорт" 'ok$' -v "$root/tests/fixtures/empty-cf:/src:ro" --entrypoint /bin/sh "$image" -c '
		src=/src
		case "$EDT_VERSION" in
			2023.*)
				cp -r /src /tmp/empty
				sed -i "s/Version8_3_27/Version8_3_23/g; s/version=\"2\.20\"/version=\"2.16\"/g" \
					/tmp/empty/*.xml /tmp/empty/Languages/*.xml
				src=/tmp/empty ;;
		esac
		1cedtcli -data /tmp/ws -timeout 900 -command import --configuration-files "$src" --project /tmp/p/Пустая || exit 1
		1cedtcli -data /tmp/ws -timeout 900 -command export --project /tmp/p/Пустая --configuration-files /tmp/xml || exit 1
		test -f /tmp/xml/Configuration.xml && echo ok'
}

[ -s "$list" ] || { echo "Пустой список образов"; exit 1; }
mapfile -t images <"$list"
for image in "${images[@]}"; do
	[ -n "$image" ] || continue
	repo=${image%:*}
	tag=${image##*:}
	case ${repo##*/} in
	server | server32 | platform | thin-client)
		if [[ ${ONEC_LANGUAGES:-all} == all || ,${ONEC_LANGUAGES:-}, == *,de,* ]]; then
			expect "$image: языковые ресурсы" 'de ok' --entrypoint bash "$image" -ec '
				cd /opt/1cv8/current
				compgen -G "*_de.res" >/dev/null
				echo "de ok"'
		fi ;;
	esac
	plugin=$(plugin_version "${repo##*/}" "$tag") || exit 1
	if [[ -n $plugin ]]; then
		if [[ $(docker image inspect -f '{{.Id}}' "$image") == "$(docker image inspect -f '{{.Id}}' "${image}_$plugin")" ]] &&
			[[ $(docker image inspect -f '{{index .Config.Labels "io.github.yellow-hammer.edt.plugin.version"}}' "$image") == "$plugin" ]]; then
			pass "$image: тег плагина $plugin"
		else
			fail "$image: не совпадает тег плагина $plugin"
		fi
	fi
	case ${repo##*/} in
	jdk)
		expect "$image: javac и java" "^JDK $tag$" "$image" bash -ec '
			cd /tmp
			echo "class Hello { public static void main(String[] args) { System.out.println(\"JDK \" + Runtime.version().feature()); } }" >Hello.java
			"$JAVA_HOME/bin/javac" Hello.java
			java Hello' ;;
	gitsync)
		expect "$image: gitsync" '3\.9\.2' "$image" --version
		if [[ $tag == 8.* ]]; then
			expect "$image: git и Конфигуратор" '^ok$' --entrypoint bash "$image" -ec '
				git --version
				test -x /opt/1cv8/current/1cv8
				echo ok'
		fi ;;
	s6-overlay)
		expect "$image: s6 запустил команду" '^s6 ok$' "$image" sh -ec '
			test -x /command/s6-svstat
			echo "s6 ok"' ;;
	client-xfce)
		serves "$image: XFCE, noVNC и перезапуск x11vnc через s6" '^desktop ok$' \
			'if [ ! -s /tmp/vnc.pid ]; then
				pgrep -u usr1cv8 -x x11vnc >/tmp/vnc.pid && pkill -9 -u usr1cv8 -x x11vnc
				false
			else
				pgrep -u usr1cv8 -x xfwm4 && pgrep -u usr1cv8 -x xfce4-panel && pgrep -u usr1cv8 -x 1cv8 &&
				pgrep -u usr1cv8 -x x11vnc && ! kill -0 "$(cat /tmp/vnc.pid)" 2>/dev/null &&
				curl -fsS -o /dev/null http://127.0.0.1:6080/vnc.html && echo "desktop ok"
			fi' --network none -e "VNC_PASSWORD=$(openssl rand -hex 4)" "$image" ;;
	mcp-http)
		serves "$image: без токена HTTP 401" '^protected$' \
			'wget -S -O /dev/null http://127.0.0.1:8765/mcp 2>&1 | grep "401 Unauthorized" && echo protected' \
			--network none -e "EDT_CODEPILOT_BEARERTOKEN=$(openssl rand -hex 24)" "$image" ;;
	onescript) onescript "$image" ;;
	downloader) downloader "$image" ;;
	ci)
		onescript "$image"
		expect "$image: инструменты" 'ok$' "$image" bash -c \
			'git --version && gitsync --version && yard --version && jq --version && python3 --version && echo ok'
		;;
	postgres)
		expect "$image: без пароля инициализация запрещена" 'нужен непустой' --entrypoint bash "$image" -ec \
			'if onec-postgres postgres; then exit 1; fi; test ! -f "$PGDATA/PG_VERSION"'
		expect "$image: инициализация, TCP и повторное открытие данных" '^42$' --entrypoint bash "$image" -ec '
			head -c 26 /proc/sys/kernel/random/uuid >/tmp/key
			export POSTGRES_PASSWORD_FILE=/tmp/key
			export PGPASSWORD=$(cat /tmp/key)
			start() {
				onec-postgres postgres > /tmp/server.log 2>&1 & pid=$!
				for i in {1..60}; do pg_isready -q -h 127.0.0.1 && return 0; sleep 1; done
				cat /tmp/server.log; exit 1
			}
			start
			sql=(psql -h 127.0.0.1 -v ON_ERROR_STOP=1 -At)
			"${sql[@]}" -c "create table verify as select 42 as value"
			kill -INT "$pid"; wait "$pid"
			start
			"${sql[@]}" -c "select value from verify"
			kill -INT "$pid"; wait "$pid"'
		;;
	executor | elementscript)
		expect "$image: запуск" 'исполнител|скрипт|executor|usage|help|помощь|использован' "$image" --help ;;
	jenkins)
		if [[ $tag == *-s6 ]]; then
			serves "$image: агент Swarm от jenkins под управлением s6" '^up ' \
				'(pid=$(/command/s6-svstat -o pid /run/service/swarm) &&
					test "$(cat "/proc/$pid/comm")" = java &&
					grep -q "^Uid:[[:space:]]*10001[[:space:]]" "/proc/$pid/status" &&
					/command/s6-svstat /run/service/swarm | grep "^up ")' \
				--network none -e JENKINS_URL=http://127.0.0.1:8080 -e JENKINS_USER=offline \
				-e JENKINS_SECRET_FILE=/etc/hostname "$image"
			continue
		fi
		expect "$image: inbound" '^[0-9]+\.' "$image" inbound -version
		expect "$image: swarm" 'passwordFile' "$image" swarm -help
		if [[ $tag == *-edt ]]; then
			expect "$image: EDT и покрытие" 'Usage: Coverage41C' --entrypoint bash "$image" -ec \
				'1cedtcli -version && vrunner --version && Coverage41C --help'
		elif [[ $tag == *-full ]]; then
			# В отличие от --network none, внутренний мост даёт агенту адрес и
			# разрешаемое имя хоста, как в Kubernetes. Выхода наружу у него нет.
			agent_net=$(docker network create --internal "nest-agent-$$-$runs") || exit 1
			trap 'docker network rm "$agent_net" >/dev/null' EXIT
			expect "$image: 1С, VA, скриншот, noVNC и Coverage41C от jenkins" '^full ok$' \
				--network "$agent_net" --hostname nest-agent --ulimit core=0 \
				-e ONEC_NEST_VNC=1 -e VNC_PASSWORD_FILE=/etc/hostname \
				--entrypoint 1c-nest-display "$image" bash -ec '
				test "$(id -u)" = 10001
				getent hosts "$(hostname)"
				test -s "$VANESSA_AUTOMATION"
				test -d "$EDT_LOCATION"
				vrunner --version
				ibcmd infobase create --db-path=/tmp/test-ib
				test -s /tmp/test-ib/1Cv8.1CD
				Coverage41C --help
				nircmd savescreenshot /tmp/screen.png
				test -s /tmp/screen.png
				curl -fsS -o /dev/null http://127.0.0.1:6080/vnc.html
				echo "full ok"'
			docker network rm "$agent_net" >/dev/null || exit 1
			trap - EXIT
		fi
		;;
	web)
		for mode in base dual storage; do
			serves "$image: Apache, $mode" '^ready$' 'curl -fsS http://127.0.0.1:8080/health' \
				-e ONEC_WEB_MODE="$mode" "$image"
		done ;;
	thin-client)
		expect "$image: только тонкий клиент, без сервера и Конфигуратора" 'thin ok' --entrypoint bash "$image" -ec '
			cd /opt/1cv8/current; test -x 1cv8c; test ! -e 1cv8; test ! -e ragent
			LD_LIBRARY_PATH=$PWD ldd 1cv8c > /tmp/linked
			if grep "not found" /tmp/linked; then exit 1; fi
			echo "thin ok"' ;;
	rac-gui)
		expect "$image: окно монитора RAC" 'RAC GUI OK' --network none -e ONEC_NEST_VNC=0 "$image" --check ;;
	oscript-utils | test-utils)
		expect "$image: Packman, Deployka, Vanessa Automation и vanessa-runner" 'tools ok' --entrypoint bash "$image" -ec '
			packman version | grep -Fx 0.8.0
			deployka help > /tmp/usage
			grep -q loadcfg /tmp/usage
			test -s "$VANESSA_AUTOMATION"
			vrunner --version
			echo "tools ok"'
		if [[ ${repo##*/} == oscript-utils ]]; then
			expect "$image: git и yard" 'git ok' "$image" bash -ec 'gitsync --version; yard --version; echo "git ok"'
			continue
		fi
		expect "$image: снимок экрана" 'screen ok' -e ONEC_NEST_VNC=0 "$image" bash -ec \
			'nircmd savescreenshot /tmp/test.png && test -s /tmp/test.png && echo "screen ok"' ;;
	sonar-scanner)
		expect "$image: сканер и справка BSL" 'SonarScanner CLI' --entrypoint sh "$image" -ec \
			'test -s "$ONEC_HELP/shcntx_ru.hbk"; test "$SONAR_SCANNER_SKIP_JRE_PROVISIONING" = true
			test "$(command -v java)" = "$JAVA_HOME/bin/java"; javac -version | grep "^javac 25[.]"; sonar-scanner --version' ;;
	coverage)
		expect "$image: Coverage41C" 'Usage: Coverage41C' "$image" --help ;;
	edt-vrunner)
		expect "$image: EDT и vanessa-runner" '^3\.' --entrypoint sh "$image" -ec '1cedtcli -version && vrunner --version' ;;
	edt-desktop)
		serves "$image: рабочий стол EDT и Disable Editing" '^ready$' \
			'grep -q "^org.mard.dt.editing.ui," "$EDT_HOME/configuration/org.eclipse.equinox.simpleconfigurator/bundles.info" && curl -fsS -o /dev/null http://127.0.0.1:6080/ && xwininfo -display :0 -root -tree | grep -q "1C:Enterprise Development Tools" && echo ready' --network none --hostname localhost "$image" ;;
	edt-mcp | edt-codepilot)
		expect "$image: MCP initialize и tools/list" 'MCP tools: [1-9]' --network none "$image" --check ;;
	server32)
		expect "$image: 32-разрядные службы кластера и хранилища" '^i386$' "$image" bash -ec '
			cd /opt/1cv8/current
			test "$(basename "$(pwd -P)")" = "$ONEC_VERSION"
			for bin in ragent rmngr rphost ras rac crserver; do
				test "$(od -An -t u1 -j4 -N1 "$bin" | tr -d " ")" = 1
			done
			test ! -e ibcmd && test ! -e ibsrv || exit 1
			dpkg --print-architecture'
		cluster "$image" ;;
	server) server "$image" "${tag%%-*}" ;;
	platform) client "$image" "${tag%%-*}" ;;
	client-vnc) client_vnc "$image" ;;
	vrunner) vrunner "$image" ;;
	edt) edt "$image" "$tag" ;;
	*) fail "$image: нет проверок" ;;
	esac
done
exit "$failed"
