#!/bin/bash
# Запускаем EDT без внешних интерфейсов. Даже старые плагины, слушающие 0.0.0.0, остаются изолированными.
set -euo pipefail
if [[ -n $(find /sys/class/net -mindepth 1 -maxdepth 1 ! -name lo -print -quit) ]]; then
	echo "Для MCP запустите контейнер с --network none" >&2
	exit 2
fi
umask 077
transport=${MCP_TRANSPORT:-stdio}
case "$transport" in
	stdio) ;;
	unix) rm -f /run/mcp/edt.sock ;;
	*) echo "MCP_TRANSPORT должен быть stdio или unix" >&2; exit 2 ;;
esac
rm -f /tmp/bearer
cp "$EDT_HOME/1cedt.ini" /tmp/plugin.ini
if [[ -n ${EDT_JAVA_XMX:-} ]]; then
	[[ $EDT_JAVA_XMX =~ ^[1-9][0-9]*[mMgG]$ ]] || { echo 'Ожидается EDT_JAVA_XMX вида 4g' >&2; exit 2; }
	printf '\n-Xmx%s\n' "$EDT_JAVA_XMX" >>/tmp/plugin.ini
fi
ws=${WORKSPACE_DIR:-/workspace}
prefs=$ws/.metadata/.plugins/org.eclipse.core.runtime/.settings
mkdir -p "$prefs"
if [[ $MCP_PLUGIN == ditrix ]]; then
	config=$prefs/com.ditrix.edt.mcp.server.prefs
	if [[ ! -e $config ]]; then
		printf '%s\n' eclipse.preferences.version=1 mcpServerAutoStart=true mcpServerPort=8765 >"$config"
	fi
else
	file=${EDT_CODEPILOT_BEARERTOKEN_FILE:-${MCP_TOKEN_FILE:-}}
	if [[ -n $file ]]; then
		token=$(cat "$file")
	elif [[ -n ${EDT_CODEPILOT_BEARERTOKEN:-} ]]; then
		token=$EDT_CODEPILOT_BEARERTOKEN
	elif [[ $transport == stdio ]]; then
		token=$(cat /proc/sys/kernel/random/uuid)
	else
		echo 'Для CodePilot по HTTP укажите MCP_TOKEN_FILE' >&2
		exit 2
	fi
	[[ $token =~ ^[a-zA-Z0-9._~+/=-]{20,}$ ]] || { echo 'Неверный формат токена CodePilot' >&2; exit 2; }
	printf '%s\n' "$token" >/tmp/bearer
	printf '\n-Dcodepilot.mcp.host.http.bearerToken=%s\n' "$token" >>/tmp/plugin.ini
	unset token
fi
unset EDT_CODEPILOT_BEARERTOKEN
xvfb-run -a "$EDT_HOME/1cedt" --launcher.ini /tmp/plugin.ini -nosplash -consoleLog -noexit -data "$ws" \
	</dev/null >/tmp/edt.log 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for _ in {1..180}; do
	# У разных выпусков проверка /health может требовать токен. Проверяем
	# готовность HTTP здесь, далее выполняем настоящий MCP initialize.
	if curl --noproxy '*' -sS -m 2 http://127.0.0.1:8765/health >/dev/null 2>&1; then
		if [[ $transport == unix ]]; then
			socat UNIX-LISTEN:/run/mcp/edt.sock,fork,mode=0600,unlink-early TCP:127.0.0.1:8765 &
			proxy=$!
			trap 'kill "$proxy" "$pid" 2>/dev/null || true; rm -f /run/mcp/edt.sock' EXIT
			wait -n "$pid" "$proxy"
			exit 1
		fi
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
