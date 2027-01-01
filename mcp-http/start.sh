#!/bin/sh
set -eu
umask 077
if [ -n "${MCP_TOKEN_FILE:-}" ]; then
	MCP_TOKEN=$(cat "$MCP_TOKEN_FILE")
else
	MCP_TOKEN=${EDT_CODEPILOT_BEARERTOKEN:-}
fi
case "$MCP_TOKEN" in
	*[!A-Za-z0-9._~+/=-]*|'') echo 'Нужен корректный токен MCP' >&2; exit 2 ;;
esac
[ "${#MCP_TOKEN}" -ge 20 ] || { echo 'Токен MCP слишком короткий' >&2; exit 2; }
case "$MCP_SERVER_PORT" in *[!0-9]*|'') exit 2 ;; esac
[ "$MCP_SERVER_PORT" -gt 1023 ] && [ "$MCP_SERVER_PORT" -le 65535 ] || exit 2
export MCP_TOKEN
envsubst "\$MCP_TOKEN \$MCP_SERVER_PORT" </etc/nginx/mcp.conf.in >/tmp/mcp.conf
unset MCP_TOKEN EDT_CODEPILOT_BEARERTOKEN
exec nginx -c /tmp/mcp.conf -g 'daemon off;'
