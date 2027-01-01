#!/bin/bash
# Публикация только пустого образа в два изолированных реестра на runner.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
export DOCKER_CONFIG="$tmp/docker"
mkdir "$DOCKER_CONFIG"
private='' public=''
src="ghcr.io/test/nest/server:8.3.27.15"
cleanup() {
	for id in "$private" "$public"; do
		[[ -z $id ]] || docker rm -fv "$id" >/dev/null || true
	done
	rm -rf "$tmp"
}
trap cleanup EXIT
umask 077
cat /proc/sys/kernel/random/uuid >"$tmp/key"
docker run --rm -i --entrypoint htpasswd httpd:2.4-alpine -Bni nest <"$tmp/key" >"$tmp/auth"
private=$(docker run -d -p 127.0.0.1::5000 -v "$tmp/auth:/auth/htpasswd:ro" \
	-e REGISTRY_AUTH=htpasswd -e REGISTRY_AUTH_HTPASSWD_REALM=nest \
	-e REGISTRY_AUTH_HTPASSWD_PATH=/auth/htpasswd registry:2.8.3)
public=$(docker run -d -p 127.0.0.1::5000 registry:2.8.3)
auth=$(docker port "$private" 5000/tcp)
open=$(docker port "$public" 5000/tcp)
export EXTERNAL=true PUBLISH=true GITHUB_REPOSITORY=test/nest GITHUB_REF=refs/heads/main
export GITHUB_EVENT_NAME=workflow_dispatch IMAGE_SOURCE=https://github.com/test/nest
printf 'FROM scratch\nCOPY <<EOF /check\nok\nEOF\n' | docker build -qt "$src" -
echo "$src" >"$tmp/list"
docker login "$auth" --username nest --password-stdin <"$tmp/key"
NEST_REGISTRY="$auth/org/nest" bash scripts/publish.sh "$tmp/list" 8.3.27.15 8.3.27
for tag in 8.3.27.15 8.3.27; do
	docker pull -q "$auth/org/nest/server:$tag"
done
if NEST_REGISTRY="$open/org/nest" bash scripts/publish.sh "$tmp/list" >"$tmp/result" 2>&1; then
	echo "Публикация в открытый реестр не остановлена" >&2
	exit 1
fi
grep -q 'Доступен анонимный pull' "$tmp/result"
if docker pull -q "$open/org/nest/server:8.3.27.15"; then exit 1; fi
echo 'Закрытый реестр принял оба тега. В открытом только пустой маркер.'
