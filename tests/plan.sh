#!/bin/bash
# Без GHCR и releases.1c.ru. Проверяем план и порядок сборки со стендами внешних команд.
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export PATH="$temp:$PATH" DOWNLOADER_IMAGE=test GITHUB_REPOSITORY=org/1c-nest
export EVENT=workflow_dispatch REF=refs/heads/main PUBLISH=true EDT=- PLATFORM='8.3.27.15 8.3.27'
export GITHUB_OUTPUT="$temp/output"
cat > "$temp/docker" <<'STUB'
#!/bin/bash
case $1 in
run) echo "${RELEASE:-8.3.27.15}" ;;
manifest)
	[ "$3" != "${MISSING:-}" ] || exit 1
	if [ "$3" = "${OLD:-}" ]; then echo stale; else echo current; fi ;;
build|image|pull) exit 0 ;;
*) exit 42 ;;
esac
STUB
chmod +x "$temp/docker"

plan() {
	: >"$GITHUB_OUTPUT"
	bash scripts/plan.sh
}
plan
grep -Fx 'publish=true' "$GITHUB_OUTPUT"
grep -Fx 'platform=[{"version":"8.3.27.15","line":"8.3.27"}]' "$GITHUB_OUTPUT"
REF=refs/heads/feature/images plan
grep -Fx 'publish=false' "$GITHUB_OUTPUT"
NEW_ONLY=true plan
grep -Fx 'platform=[]' "$GITHUB_OUTPUT"
for problem in MISSING OLD; do
	export "$problem=ghcr.io/org/1c-nest/client-vnc:8.3.27"
	NEW_ONLY=true plan
	grep -F '"line":"8.3.27"' "$GITHUB_OUTPUT"
	unset "$problem"
done
if PLATFORM='8.3.*' plan || RELEASE=8.5.1.1 plan; then exit 1; fi
EVENT=pull_request BASE=HEAD HEAD=HEAD plan
grep -Fx 'platform=[]' "$GITHUB_OUTPUT"
grep -Fx 'publish=false' "$GITHUB_OUTPUT"

export IMAGE_PREFIX=local DISTR="$temp"
CHANGED=vnc bash scripts/build.sh platform 8.3.27.15 >"$temp/tags"
diff -u - "$temp/tags" <<'TAGS'
local/client-vnc:8.3.27.15
local/vrunner:8.3.27.15-vnc
local/vrunner:8.3.27.15-vrunner2-vnc
TAGS
CHANGED=client bash scripts/build.sh platform 8.3.27.15 >"$temp/tags"
[ "$(wc -l <"$temp/tags")" -eq 6 ]
grep -Fx local/platform:8.3.27.15 "$temp/tags"
if GITHUB_REF=refs/pull/42/merge bash scripts/publish.sh "$temp/tags"; then exit 1; fi
