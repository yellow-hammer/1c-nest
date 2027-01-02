#!/bin/bash
# Один backend на проект. Снаружи доступен только порт с авторизацией.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${IMAGE_PREFIX:?}" "${VERSION:?}"
tmp=$(mktemp -d)
export MCP_TOKEN_FILE="$tmp/mcp" MCP_PORT=0 EDT_TAG="$VERSION" EDT_JAVA_XMX=4g
export MCP_IMAGE
project="nest-mcp-$(cat /proc/sys/kernel/random/uuid)"
stack=(docker compose --project-name "$project" -f deploy/compose.mcp.yaml)
cleanup() {
	"${stack[@]}" down -v --timeout 15
	rm -f "$MCP_TOKEN_FILE"
	rmdir "$tmp"
}
trap cleanup EXIT
cat /proc/sys/kernel/random/uuid >"$MCP_TOKEN_FILE"
chmod 0444 "$MCP_TOKEN_FILE"
docker build -q -t "$IMAGE_PREFIX/mcp-http:1" mcp-http
for MCP_IMAGE in edt-mcp edt-codepilot; do
	if [[ -n ${RELEASE_TARGET:-} && $RELEASE_TARGET != "$MCP_IMAGE:$VERSION" ]]; then continue; fi
	"${stack[@]}" up -d --wait --wait-timeout 480 --pull never
	addr=$("${stack[@]}" port http 8765)
	python3 -B tests/mcp-http.py "${addr##*:}" "$MCP_TOKEN_FILE"
	echo "HTTP $MCP_IMAGE: проверены токен, initialize и tools/list"
	"${stack[@]}" down -v --timeout 15
done
