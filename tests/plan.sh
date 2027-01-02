#!/bin/bash
# Без GHCR и releases.1c.ru. Проверяем план и порядок сборки со стендами внешних команд.
set -euo pipefail
cd "$(dirname "$0")/.."
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
export PATH="$temp:$PATH" DOWNLOADER_IMAGE=test GITHUB_REPOSITORY=org/1c-nest
unset DOCKERHUB_MODE DOCKERHUB_NAMESPACE MATRIX_PREVIEW RELEASE_TARGET SONAR_SCANNER_VERSION BUILD_JENKINS_FULL
export EVENT=workflow_dispatch REF=refs/heads/main PUBLISH=true EDT=- PLATFORM='8.3.27.15 8.3.27'
export GITHUB_OUTPUT="$temp/output"
cat > "$temp/docker" <<'STUB'
#!/bin/bash
case $1 in
push|tag) echo "$*" >>"$PUSH_LOG" ;;
run) echo "${RELEASE:-8.3.27.15}" ;;
--config)
	if [[ ${HUB_OPEN:-false} == true ]]; then exit 0; fi
	echo 'unauthorized: authentication required' >&2
	exit 1 ;;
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
# Ознакомительные сборки не должны попадать в публикацию или план по расписанию.
if ONEC_PREVIEW=true plan || ONEC_PREVIEW=true PUBLISH=false EVENT=schedule plan ||
	ONEC_PREVIEW=true PUBLISH=false NEW_ONLY=true plan; then exit 1; fi
ONEC_PREVIEW=true PUBLISH=false EDT='' PLATFORM=8.5.4 RELEASE=8.5.4.2145 plan
grep -Fx 'publish=false' "$GITHUB_OUTPUT"
grep -Fx 'edt=[]' "$GITHUB_OUTPUT"
grep -Fx 'platform=[{"version":"8.5.4.2145","line":"8.5.4"}]' "$GITHUB_OUTPUT"
jq -e '.platform | index("8.5.4") != null' versions.json
PLATFORM=8.5.4 RELEASE=8.5.4.2145-preview plan
grep -Fx 'publish=true' "$GITHUB_OUTPUT"
grep -Fx 'platform=[{"version":"8.5.4.2145","line":"8.5.4","preview":true}]' "$GITHUB_OUTPUT"
PLATFORM=8.5.4 RELEASE=8.5.4.2200 plan
grep -Fx 'platform=[{"version":"8.5.4.2200","line":"8.5.4"}]' "$GITHUB_OUTPUT"
if PLATFORM=8.5.4.2145 RELEASE=8.5.4.2200 plan; then exit 1; fi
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

printf '#!/bin/sh\necho deploy/helm/1c-nest/templates/jobs.yaml\n' >"$temp/git"
chmod +x "$temp/git"
EVENT=pull_request BASE=HEAD HEAD=HEAD PLATFORM='' EDT='' plan
grep -Fx 'changed=all' "$GITHUB_OUTPUT"
grep -Fx 'tools=false' "$GITHUB_OUTPUT"
grep -Fx 'edt=[]' "$GITHUB_OUTPUT"
grep -Fx 'platform=[{"version":"8.3.27.15","line":"8.3.27"}]' "$GITHUB_OUTPUT"
grep -Fx 'publish=false' "$GITHUB_OUTPUT"
rm "$temp/git"

EXTERNAL=true NEST_REGISTRY=registry.example.org:5000/org/nest plan
grep -Fx 'publish=true' "$GITHUB_OUTPUT"
for invalid in '' 'registry' 'https://registry.example.org/repo' 'registry.example.org/../x'; do
	if EXTERNAL=true NEST_REGISTRY="$invalid" plan; then exit 1; fi
done
if EXTERNAL=true NEST_REGISTRY=localhost:5000/team NEW_ONLY=true plan; then exit 1; fi
if EXTERNAL=true NEST_REGISTRY=localhost:5000/team EVENT=pull_request plan; then exit 1; fi

export IMAGE_PREFIX=local DISTR="$temp"
make --no-print-directory all VERSION=8.3.27.15 >"$temp/default"
diff -u - "$temp/default" <<'TAGS'
local/server:8.3.27.15
local/platform:8.3.27.15
local/thin-client:8.3.27.15
local/web:8.3.27.15
TAGS
ONEC_VERSION=8.3.27.15 make --no-print-directory all | diff -u "$temp/default" -
make --no-print-directory sonar-scanner VERSION=8.3.27.15 SONAR_SCANNER_VERSION=12.5.0.4351_8.5.0 |
	grep -Fx local/sonar-scanner:8.3.27.15-scanner-12.5.0.4351_8.5.0
if SONAR_SCANNER_VERSION=latest bash scripts/build.sh component sonar-scanner 8.3.27.15; then exit 1; fi
SONAR_SCANNER_VERSION=12.5.0.4351_8.5.0 PLATFORM=8.3.27.15 plan
grep -Fx 'release=sonar-scanner:8.3.27.15-scanner-12.5.0.4351_8.5.0' "$GITHUB_OUTPUT"
if SONAR_SCANNER_VERSION=latest PLATFORM=8.3.27.15 plan; then exit 1; fi
make --no-print-directory client-xfce sonar-scanner VERSION=8.3.27.15 >"$temp/make"
diff -u - "$temp/make" <<'TAGS'
local/platform:8.3.27.15
local/client-vnc:8.3.27.15
local/client-xfce:8.3.27.15
local/sonar-scanner:8.3.27.15
TAGS
make --no-print-directory server VERSION=8.3.27.15 | grep -Fx local/server:8.3.27.15
CHANGED=vnc bash scripts/build.sh platform 8.3.27.15 >"$temp/tags"
diff -u - "$temp/tags" <<'TAGS'
local/client-vnc:8.3.27.15
local/client-xfce:8.3.27.15
local/rac-gui:8.3.27.15
local/vrunner:8.3.27.15-vnc
local/vrunner:8.3.27.15-vrunner2-vnc
local/test-utils:8.3.27.15
TAGS
CHANGED=client bash scripts/build.sh platform 8.3.27.15 >"$temp/tags"
[ "$(wc -l <"$temp/tags")" -eq 14 ]
grep -Fx local/platform:8.3.27.15 "$temp/tags"
if GITHUB_REF=refs/pull/42/merge bash scripts/publish.sh "$temp/tags"; then exit 1; fi

CHANGED=all BUILD_JENKINS_FULL=true bash scripts/build.sh platform 8.3.27.15 >"$temp/all"
[ "$(wc -l <"$temp/all")" -eq 18 ]
grep -Fx local/jenkins:8.3.27.15-full "$temp/all"
grep -Fx local/jenkins:8.3.27.15-full-s6 "$temp/all"
grep -Fx local/gitsync:8.3.27.15 "$temp/all"
grep -Fx local/jenkins:8.3.27.15-vrunner-s6 "$temp/all"
grep -Fx local/jenkins:8.3.27.15-vrunner "$temp/all"
grep -Fx local/web:8.3.27.15 "$temp/all"
bash scripts/build.sh server32 8.3.27.15 | tee "$temp/server32.tags" | grep -Fx local/server32:8.3.27.15
if bash scripts/build.sh server32 8.5.1.15; then exit 1; fi
MISSING=ghcr.io/org/1c-nest/server32:8.3.27 NEW_ONLY=true plan
grep -F '"line":"8.3.27"' "$GITHUB_OUTPUT"
for release in 2023.3.6 2024.2.6 2025.2.2 2025.2.3 2025.2.6 2026.1.3; do
	bash scripts/build.sh edt "$release" >"$temp/edt"
	grep -Fx "local/jenkins:$release-edt" "$temp/edt"
	grep -Fx "local/coverage:$release" "$temp/edt"
	grep -Fx "local/edt-desktop:$release" "$temp/edt"
	if [[ $release == 2026.1.* || $release == 2025.2.[36] ]]; then
		grep -Fx "local/edt-codepilot:$release" "$temp/edt"
		grep -Fx "local/edt-mcp:$release" "$temp/edt"
	else
		[ "$(wc -l <"$temp/edt")" -eq 6 ]
	fi
done
MISSING=ghcr.io/org/1c-nest/edt-mcp:2025.2.6_1.24.5 RELEASE=2025.2.6 EDT=2025.2 PLATFORM=- NEW_ONLY=true plan
grep -F '"line":"2025.2"' "$GITHUB_OUTPUT"
PUSH_LOG="$temp/reuse" EXECUTOR_DISTR="$temp" bash scripts/build.sh tools >"$temp/tools"
grep -Fx "tag test local/downloader:latest" "$temp/reuse"
for tool in jenkins:2.2.1-s6 jdk:17 jdk:21 jdk:25 gitsync:3.9.2 s6-overlay:3.2.3.2 mcp-http:1; do
	grep -Fx "local/$tool" "$temp/tools"
done
grep -Fx local/oscript-utils:2.2.1 "$temp/tools"
grep -Fx local/executor:3.0.2.2 "$temp/tools"
grep -Fx local/postgres:17.11 "$temp/tools"
# Каждый пакет сборки должен попасть в каталог и реальный тест kind.
cat "$temp"/{tools,all,server32.tags,edt} >"$temp/images"
python3 -B scripts/nest.py list | cut -d: -f1 | sort >"$temp/catalog"
cut -d/ -f2 "$temp/images" | cut -d: -f1 | sort -u | diff -u "$temp/catalog" -
python3 -B tests/catalog.py select <"$temp/images" | cut -d' ' -f1 >"$temp/kind"
grep -Fx edt-mcp "$temp/kind"
echo mcp-http >>"$temp/kind" # второй контейнер в Pod EDT
sort "$temp/kind" | diff -u "$temp/catalog" -
MISSING=ghcr.io/org/1c-nest/web:8.3.27 NEW_ONLY=true plan
grep -F '"line":"8.3.27"' "$GITHUB_OUTPUT"
# Разрешён только свой реестр. До проверки приватности можно отправить
# только пустой проверочный образ. При сбое GHCR публикация закрыта.
export GITHUB_REF=refs/heads/main GITHUB_EVENT_NAME=push IMAGE_SOURCE=https://github.com/org/1c-nest
export PUSH_LOG="$temp/push"
echo ghcr.io/alice/1c-nest/ci:2.2.1 >"$temp/fork"
GITHUB_REPOSITORY=Alice/1c-nest DOCKERHUB_NAMESPACE=alice bash scripts/publish.sh "$temp/fork"
grep -Fx 'push -q ghcr.io/alice/1c-nest/ci:2.2.1' "$PUSH_LOG"
if grep -F docker.io "$PUSH_LOG"; then exit 1; fi
rm "$PUSH_LOG"
cat > "$temp/curl" <<'STUB'
#!/bin/bash
echo "${STATUS:-403}"
STUB
printf '#!/bin/sh\nexit 0\n' >"$temp/sleep"
chmod +x "$temp/curl" "$temp/sleep"
(
	# Настоящие локальные Git-теги, без отправки в origin. Команды Docker пишет заглушка.
	export GIT_DIR="$temp/refs.git" GIT_AUTHOR_NAME=CI GIT_COMMITTER_NAME=CI
	export GIT_AUTHOR_EMAIL=ci@example.org GIT_COMMITTER_EMAIL=ci@example.org
	git init -q --bare -b main "$GIT_DIR"
	tree=$(git mktree </dev/null)
	sha=$(git commit-tree "$tree" -m test)
	git update-ref refs/heads/main "$sha"
	git update-ref refs/remotes/origin/main "$sha"
	export EVENT=push
	# Для каждого варианта сборки план и фильтр должны выбрать только этот образ.
	while read -r ref; do
		target=${ref#local/}
		tag=nest/${target/:/\/}
		git tag "$tag" "$sha"
		REF="refs/tags/$tag" plan >/dev/null
		grep -Fxq "release=$target" "$GITHUB_OUTPUT"
		grep -Fxq 'publish=true' "$GITHUB_OUTPUT"
		if grep -Fxq 'tools=true' "$GITHUB_OUTPUT"; then args=(tools)
		elif grep -Fxq 'edt=[]' "$GITHUB_OUTPUT"; then args=(platform 8.3.27.15)
		else args=(edt 2026.1.3); fi
		RELEASE_TARGET=$target EXECUTOR_DISTR="$temp" bash scripts/build.sh "${args[@]}" >"$temp/single"
		diff -u <(echo "$ref") "$temp/single"
	done <"$temp/images"
	git tag nest/sonar-scanner/8.3.27.15-scanner-12.5.0.4351_8.5.0 "$sha"
	REF=refs/tags/nest/sonar-scanner/8.3.27.15-scanner-12.5.0.4351_8.5.0 plan
	grep -Fxq 'release=sonar-scanner:8.3.27.15-scanner-12.5.0.4351_8.5.0' "$GITHUB_OUTPUT"
	RELEASE_TARGET=sonar-scanner:8.3.27.15-scanner-12.5.0.4351_8.5.0 bash scripts/build.sh platform 8.3.27.15 |
		grep -Fx local/sonar-scanner:8.3.27.15-scanner-12.5.0.4351_8.5.0
	export GITHUB_REF=refs/tags/nest/platform/8.3.27.15
	echo 'ghcr.io/org/1c-nest/platform:8.3.27.15' >"$temp/single"
	: >"$PUSH_LOG"
	bash scripts/publish.sh "$temp/single" 8.3.27.15
	grep -Fxq 'push -q ghcr.io/org/1c-nest/platform:8.3.27.15' "$PUSH_LOG"
	if bash scripts/publish.sh "$temp/single" 8.3.27.15 8.3.27; then exit 1; fi
	if GITHUB_REF=refs/tags/nest/web/8.3.27.15 bash scripts/publish.sh "$temp/single"; then exit 1; fi
	git tag -a nest/vrunner/8.5.4.2145-preview-vnc -m preview "$sha"
	REF=refs/tags/nest/vrunner/8.5.4.2145-preview-vnc RELEASE=8.5.4.2145-preview plan
	grep -Fq '"preview":true' "$GITHUB_OUTPUT"
	for bad in platform/8.3.27 unknown/8.3.27.15 jdk/latest platform/8.5.4.2145; do
		git tag "nest/$bad" "$sha"
		if REF="refs/tags/nest/$bad" RELEASE=8.5.4.2145-preview plan; then exit 1; fi
	done
	git update-ref refs/remotes/origin/main "$(git commit-tree "$tree" -p "$sha" -m other)"
	if REF=$GITHUB_REF plan || bash scripts/publish.sh "$temp/single"; then exit 1; fi
	rm "$PUSH_LOG"
)
if bash scripts/publish.sh "$temp/tags"; then exit 1; fi
[ ! -e "$PUSH_LOG" ]
repo=ghcr.io/org/1c-nest/vrunner
echo "$repo:8.3.27.15-vrunner2-vnc" >"$temp/tags"
if ONEC_PREVIEW=true bash scripts/publish.sh "$temp/tags"; then exit 1; fi
[ ! -e "$PUSH_LOG" ]
for status in 200 503; do
	: >"$PUSH_LOG"
	if STATUS=$status bash scripts/publish.sh "$temp/tags" 8.3.27.15 8.3.27 >"$temp/denied" 2>&1; then exit 1; fi
	grep -q "^::error::" "$temp/denied"
	[ "$(cat "$PUSH_LOG")" = "push -q $repo:visibility-check" ]
done
: >"$PUSH_LOG"
bash scripts/publish.sh "$temp/tags" 8.3.27.15 8.3.27
diff -u - "$PUSH_LOG" <<TAGS
push -q $repo:visibility-check
push -q $repo:8.3.27.15-vrunner2-vnc
tag $repo:8.3.27.15-vrunner2-vnc $repo:8.3.27-vrunner2-vnc
push -q $repo:8.3.27-vrunner2-vnc
TAGS
repo=ghcr.io/org/1c-nest/edt-mcp
echo "$repo:2026.1.3" >"$temp/tags"
bash scripts/publish.sh "$temp/tags" 2026.1.3 2026.1
grep -Fx "push -q ${repo}:2026.1.3_2.18.1" "$PUSH_LOG"
grep -Fx "push -q ${repo}:2026.1_2.18.1" "$PUSH_LOG"

# Docker Hub получает идентичные теги и не принимает файлы 1С в открытые репозитории.
export DOCKERHUB_MODE=all DOCKERHUB_NAMESPACE=example
if DOCKERHUB_NAMESPACE=example/project plan || DOCKERHUB_MODE=typo plan; then exit 1; fi
MISSING=docker.io/example/platform:8.3.27 NEW_ONLY=true plan
grep -F '"line":"8.3.27"' "$GITHUB_OUTPUT"
: >"$PUSH_LOG"
if HUB_OPEN=true bash scripts/publish.sh "$temp/tags"; then exit 1; fi
if grep '^push ' "$PUSH_LOG" | grep -v ':visibility-check$'; then exit 1; fi
bash scripts/publish.sh "$temp/tags" 2026.1.3 2026.1
grep -Fx 'push -q docker.io/example/edt-mcp:2026.1_2.18.1' "$PUSH_LOG"
: >"$PUSH_LOG"
echo 'ghcr.io/org/1c-nest/vrunner:8.5.4.2145-vnc' >"$temp/tags"
MATRIX_PREVIEW=true bash scripts/publish.sh "$temp/tags" 8.5.4.2145 8.5.4
for prefix in docker.io/example ghcr.io/org/1c-nest; do
	grep -Fx "push -q $prefix/vrunner:8.5.4.2145-preview-vnc" "$PUSH_LOG"
	grep -Fx "push -q $prefix/vrunner:8.5.4-preview-vnc" "$PUSH_LOG"
done
if grep -E '^push .*:8\.5\.4(\.2145)?-vnc' "$PUSH_LOG"; then exit 1; fi
: >"$PUSH_LOG"
printf 'ghcr.io/org/1c-nest/%s\n' platform:8.3.27.15 ci:2.2.1 >"$temp/tags"
DOCKERHUB_MODE=public bash scripts/publish.sh "$temp/tags"
grep -Fx 'push -q docker.io/example/ci:2.2.1' "$PUSH_LOG"
grep -Fx 'push -q ghcr.io/org/1c-nest/platform:8.3.27.15' "$PUSH_LOG"
if grep -F 'docker.io/example/platform:' "$PUSH_LOG"; then exit 1; fi
unset DOCKERHUB_MODE DOCKERHUB_NAMESPACE

# Подменённый архив из кэша не должен попасть в слой образа.
echo incorrect >"$temp/cache.zip"
if LC_ALL=C bash onescript/download.sh 2.2.1 "$temp/cache.zip" >"$temp/sha" 2>&1; then exit 1; fi
grep -q "cache.zip: FAILED" "$temp/sha"

# Каталог может содержать только ознакомительную версию запрошенной линейки.
cat >"$temp/yard" <<'STUB'
#!/bin/bash
[[ $YARD_RELEASES_TIMEOUT == "${EXPECTED_HTTP_TIMEOUT:-300}" ]] || exit 1
echo "$*" > "$YARD_LOG"
cat >"${!#}" <<'LIST'
[{"Версии":[{"Версия":"8.5.1.10","Бета":false},{"Версия":"8.5.1.9","Бета":false},
{"Версия":"8.5.1.11","Бета":true},{"Версия":"8.5.4.2145","Бета":true}]}]
LIST
STUB
chmod +x "$temp/yard"
export ONEC_LOGIN=test ONEC_PASSWORD=test YARD_LOG="$temp/yard.log"
latest() {
	bash downloader/onec-download latest platform "$1"
}
unset YARD_RELEASES_TIMEOUT
[ "$(latest 8.5.1)" = 8.5.1.10 ]
[ "$(EXPECTED_HTTP_TIMEOUT=90 YARD_RELEASES_TIMEOUT=90 latest 8.5.1)" = 8.5.1.10 ]
if latest 8.5.4 || grep -q -- --get-beta-versions "$YARD_LOG"; then exit 1; fi
[ "$(ONEC_PREVIEW=true latest 8.5.4)" = 8.5.4.2145 ]
grep -q -- --get-beta-versions "$YARD_LOG"
[ "$(bash downloader/onec-download matrix platform 8.5.4)" = 8.5.4.2145-preview ]
sed -i 's/"Версии":\[/"Версии":[{"Версия":"8.5.4.2100","Бета":false},/' "$temp/yard"
[ "$(bash downloader/onec-download matrix platform 8.5.4)" = 8.5.4.2100 ]
[ "$(bash downloader/onec-download matrix platform 8.5.4.2145)" = 8.5.4.2145-preview ]

# OneGet получает учётную запись из окружения и точную версию без подстановки latest.
cat >"$temp/oneget" <<'STUB'
#!/bin/bash
set -eu
[[ $ONEGET_USER == test && $ONEGET_PASSWORD == test && $1 == get && $2 == --path ]]
case $4 in
platform:linux.full.x64@8.3.27.15) file=setup-full-8.3.27.15-x86_64.run; archive=server64_test.tar.gz ;;
platform:linux.full.x32@8.3.27.15) file=setup-full-8.3.27.15-i386.run; archive=server32_test.tar.gz ;;
edt:linux@2026.1.3) file=1ce-installer-cli; archive=1c_edt_distr_offline_test.tar.gz ;;
*) exit 1 ;;
esac
touch "$file"
tar -czf "$3/$archive" "$file"
STUB
chmod +x "$temp/oneget"
export ONEC_DOWNLOADER=oneget
for kind in platform server32; do bash downloader/onec-download "$kind" 8.3.27.15 "$temp/$kind"; done
bash downloader/onec-download edt 2026.1.3 "$temp/edt-test"
if bash downloader/onec-download platform 8.5.4.2145 "$temp/wrong"; then exit 1; fi
