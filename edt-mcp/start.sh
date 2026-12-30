#!/bin/bash
# MCP через stdio. Внутренний HTTP не должен попадать в сеть контейнеров.
set -euo pipefail
if [[ -n $(find /sys/class/net -mindepth 1 -maxdepth 1 ! -name lo -print -quit) ]]; then
	echo "Для MCP запустите контейнер с --network none" >&2
	exit 2
fi
umask 077
ws=${WORKSPACE_DIR:-/workspace}
prefs=$ws/.metadata/.plugins/org.eclipse.core.runtime/.settings
mkdir -p "$prefs"
if [[ $MCP_PLUGIN == ditrix ]]; then
	config=$prefs/com.ditrix.edt.mcp.server.prefs
	if [[ ! -e $config ]]; then
		printf '%s\n' eclipse.preferences.version=1 mcpServerAutoStart=true mcpServerPort=8765 >"$config"
	fi
else
	cp "$EDT_HOME/1cedt.ini" /tmp/plugin.ini
	cat /proc/sys/kernel/random/uuid >/tmp/bearer
	printf '%s\n' "-Dcodepilot.mcp.host.http.bearerToken=$(cat /tmp/bearer)" >>/tmp/plugin.ini
fi
extra=()
if [[ $MCP_PLUGIN == codepilot ]]; then extra+=(--launcher.ini /tmp/plugin.ini); fi
xvfb-run -a "$EDT_HOME/1cedt" "${extra[@]}" -nosplash -consoleLog -noexit -data "$ws" \
	</dev/null >/tmp/edt.log 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for _ in {1..180}; do
	# У разных выпусков проверка /health может требовать токен. Проверяем
	# готовность HTTP здесь, далее выполняем настоящий MCP initialize.
	if curl --noproxy '*' -sS -m 2 http://127.0.0.1:8765/health >/dev/null 2>&1; then
		python3 /usr/local/bin/bridge.py "$@"
		exit 0
	fi
	kill -0 "$pid" 2>/dev/null || break
	sleep 2
done
# При запуске Java может печатать свойства JVM, включая токен. Не копируем весь журнал.
grep -Ei 'Exception|^!MESSAGE|^!ENTRY' /tmp/edt.log | grep -viE 'token|authorization|password' | tail -25 >&2 || true
echo "Не запустился $MCP_PLUGIN" >&2
exit 1
