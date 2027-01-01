#!/bin/bash
# Сборка образов из кубиков.
#   build.sh tools               onescript 2.2.1 и 1.9.4, downloader и ci
#   build.sh platform <версия>   server, client, client-vnc и vrunner во всех вариантах
#   build.sh edt <версия>        1C:EDT
# Дистрибутив скачивается при сборке с учётной записью из ONEC_LOGIN и ONEC_PASSWORD загрузчиком
# DOWNLOADER_IMAGE (без него загрузчик собирается из репозитория) или берётся из каталога DISTR.
# CHANGED - изменённые кубики через пробел (server client vnc onescript vrunner) или all, по умолчанию all.
# Неизменённые образы, на которых строятся изменённые, берутся из реестра, а если их там нет, собираются.
# Имена образов: $IMAGE_PREFIX/<образ>:<тег>, по умолчанию 1c-nest/...
# Собранные образы печатаются по одному в строке.
set -euo pipefail
shopt -s inherit_errexit

root=$(cd "$(dirname "$0")/.." && pwd)
if command -v cygpath >/dev/null; then
	root=$(cygpath -m "$root")
fi
# shellcheck source=scripts/compat.sh
source "$root/scripts/compat.sh"
prefix=${IMAGE_PREFIX:-1c-nest}
changed=" ${CHANGED:-all} "
onescript=2.2.1
onescript_legacy=1.9.4
vrunner_legacy=2.6.2

labels=()
if [ -n "${IMAGE_SOURCE:-}" ]; then
	labels+=(--label "org.opencontainers.image.source=$IMAGE_SOURCE")
fi
if [ -n "${IMAGE_REVISION:-}" ]; then
	labels+=(--label "org.opencontainers.image.revision=$IMAGE_REVISION")
fi

stages=()
# shellcheck disable=SC2317,SC2329 # вызывается из trap
cleanup() {
	[ ${#stages[@]} -eq 0 ] || docker image rm "${stages[@]}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# Образ, который публикуется
build() {
	local tag=$1 meta=() name=${1%:*} plugin
	shift
	if [[ ${tag##*:} =~ ^[0-9] ]]; then
		meta=(--label "org.opencontainers.image.version=${tag##*:}")
	fi
	plugin=$(plugin_version "${name##*/}" "${tag##*:}")
	if [[ -n $plugin ]]; then
		meta+=(-t "${tag}_$plugin" --label "io.github.yellow-hammer.edt.plugin.version=$plugin")
	fi
	docker build "${labels[@]}" "${meta[@]}" -t "$tag" "$@" >&2
	echo "$tag"
}

# Промежуточный образ цепочки
stage() {
	local tag=$1
	shift
	docker build -t "$tag" "$@" >&2
	stages+=("$tag")
}

changed() {
	[[ $changed == *" all "* || $changed == *" $1 "* ]]
}

# Образ есть локально или скачан из реестра
available() {
	docker image inspect "$1" >/dev/null 2>&1 || docker pull -q "$1" >/dev/null 2>&1
}

# Аргументы сборки образов со стадией distr
distr=()
distr_args() {
	[ ${#distr[@]} -eq 0 ] || return 0
	if [ -n "${DISTR:-}" ]; then
		distr=(--build-context "distr=$DISTR" --build-arg "ONEC_LANGUAGES=${ONEC_LANGUAGES:-all}")
		return 0
	fi
	if [ -z "${ONEC_LOGIN:-}" ] || [ -z "${ONEC_PASSWORD:-}" ]; then
		echo 'Нужен дистрибутив: каталог в DISTR или учётная запись releases.1c.ru в ONEC_LOGIN и ONEC_PASSWORD' >&2
		exit 1
	fi
	if [ -z "${DOWNLOADER_IMAGE:-}" ]; then
		stage 1c-nest-build/onescript "$root/onescript"
		stage 1c-nest-build/downloader --build-arg BASE_IMAGE=1c-nest-build/onescript "$root/downloader"
		DOWNLOADER_IMAGE=1c-nest-build/downloader
	fi
	distr=(--build-arg "ONEC_LANGUAGES=${ONEC_LANGUAGES:-all}" --build-arg "DOWNLOADER_IMAGE=$DOWNLOADER_IMAGE" --secret id=ONEC_LOGIN --secret id=ONEC_PASSWORD)
	distr+=(--build-arg "ONEC_DOWNLOADER=${ONEC_DOWNLOADER:-yard}")
	if [ "${ONEC_PREVIEW:-}" = true ] || [ "${MATRIX_PREVIEW:-}" = true ]; then
		distr+=(--build-arg ONEC_PREVIEW=true)
	fi
}

executor() {
	local product=$1 version=$2 args=()
	if [[ -n ${EXECUTOR_DISTR:-} ]]; then
		args+=(--build-context "archive=$EXECUTOR_DISTR")
	else
		: "${DEV1C_EXECUTOR_API_KEY:?Нужен секрет developer.1c.ru или EXECUTOR_DISTR}"
		args+=(--secret id=DEV1C_EXECUTOR_API_KEY)
	fi
	build "$prefix/$product:$version" --build-arg PRODUCT="$product" --build-arg VERSION="$version" \
		"${args[@]}" "$root/executor"
}

jenkins() {
	local tag=$1
	shift
	build "$prefix/jenkins:$tag" "$@" "$root/jenkins"
	build "$prefix/jenkins:$tag-s6" --target swarm --build-arg BASE_IMAGE="$prefix/jenkins:$tag" "$root/s6-overlay"
}

tools() {
	build "$prefix/onescript:$onescript" "$root/onescript"
	build "$prefix/onescript:$onescript_legacy" --build-arg ONESCRIPT_VERSION="$onescript_legacy" "$root/onescript"
	if [[ -n ${DOWNLOADER_IMAGE:-} ]]; then
		docker tag "$DOWNLOADER_IMAGE" "$prefix/downloader:latest"
		echo "$prefix/downloader:latest"
	else
		build "$prefix/downloader:latest" --build-arg BASE_IMAGE="$prefix/onescript:$onescript" "$root/downloader"
	fi
	build "$prefix/ci:$onescript" --build-arg BASE_IMAGE="$prefix/downloader:latest" "$root/ci"
	build "$prefix/gitsync:3.9.2" --build-arg BASE_IMAGE="$prefix/onescript:$onescript" --target gitsync "$root/ci"
	for jdk in 17 21; do
		build "$prefix/jdk:$jdk" --build-arg OPENJDK_VERSION="$jdk" "$root/jdk"
	done
	build "$prefix/jdk:25" --target jdk "$root/sonar-scanner"
	build "$prefix/s6-overlay:3.2.3.2" "$root/s6-overlay"
	build "$prefix/mcp-http:1" "$root/mcp-http"
	stage 1c-nest-build/ci-runner --build-arg BASE_IMAGE="$prefix/ci:$onescript" "$root/vrunner"
	build "$prefix/oscript-utils:$onescript" --target tools --build-arg BASE_IMAGE=1c-nest-build/ci-runner "$root/test-utils"
	jenkins "$onescript" --build-arg BASE_IMAGE="$prefix/ci:$onescript"
	build "$prefix/postgres:17.11" "$root/postgres"
	if [[ -n ${DEV1C_EXECUTOR_API_KEY:-} || -n ${EXECUTOR_DISTR:-} ]]; then
		executor executor "${EXECUTOR_VERSION:-3.0.2.2}"
	else
		echo "Для сборки Исполнителя задайте DEV1C_EXECUTOR_API_KEY или EXECUTOR_DISTR" >&2
	fi
}

# vanessa-runner 3 и 2 поверх образа $2; $3 дописывается к тегам
vrunners() {
	local version=$1 base=$2 suffix=$3
	stage "1c-nest-build/onescript:$version$suffix" --build-arg BASE_IMAGE="$base" "$root/onescript"
	build "$prefix/vrunner:$version$suffix" \
		--build-arg BASE_IMAGE="1c-nest-build/onescript:$version$suffix" "$root/vrunner"
	stage "1c-nest-build/onescript-legacy:$version$suffix" --build-arg BASE_IMAGE="$base" \
		--build-arg ONESCRIPT_VERSION="$onescript_legacy" "$root/onescript"
	build "$prefix/vrunner:$version-vrunner2$suffix" \
		--build-arg BASE_IMAGE="1c-nest-build/onescript-legacy:$version$suffix" \
		--build-arg VRUNNER_VERSION="$vrunner_legacy" "$root/vrunner"
}

server32() {
	local version=$1
	[[ $version =~ ^8\.3\.[0-9]+\.[0-9]+$ ]] || { echo "Для server32 укажите сборку 8.3" >&2; exit 1; }
	distr_args
	build "$prefix/server32:$version" --platform linux/386 --build-arg DIST_KIND=server32 \
		--build-arg BASE_IMAGE=debian:bookworm-slim "${distr[@]}" --build-arg ONEC_VERSION="$version" "$root/server"
}

component() {
	local name=$1 version=$2
	local client="$prefix/platform:$version" vnc="$prefix/client-vnc:$version"
	case $name in
	server | client | thin-client)
		distr_args
		case $name in
		server) build "$prefix/server:$version" "${distr[@]}" --build-arg ONEC_VERSION="$version" "$root/server" ;;
		client) build "$client" "${distr[@]}" --build-arg ONEC_VERSION="$version" "$root/client" ;;
		thin-client) build "$prefix/thin-client:$version" "${distr[@]}" --build-arg ONEC_VERSION="$version" \
			--target thin-client --build-arg CLIENT=thin "$root/client" ;;
		esac ;;
	web) build "$prefix/web:$version" --build-arg BASE_IMAGE="$prefix/server:$version" "$root/web" ;;
	sonar-scanner) build "$prefix/sonar-scanner:$version" --build-arg BASE_IMAGE="$client" --build-arg ONEC_VERSION="$version" "$root/sonar-scanner" ;;
	client-vnc) build "$vnc" --build-arg BASE_IMAGE="$client" "$root/vnc" ;;
	client-xfce) build "$prefix/client-xfce:$version" --build-arg BASE_IMAGE="$vnc" --target desktop "$root/s6-overlay" ;;
	rac-gui) build "$prefix/rac-gui:$version" --build-arg BASE_IMAGE="$vnc" "$root/rac-gui" ;;
	*) echo "Неизвестный образ: $name" >&2; exit 2 ;;
	esac
}

platform() {
	local version=$1
	local client="$prefix/platform:$version" vnc="$prefix/client-vnc:$version"
	local runner=0 new_client=0 new_vnc=0
	if changed onescript || changed vrunner; then
		runner=1
	fi

	if changed server; then
		component server "$version"
		if [[ $version == 8.3.27.* && -z ${DISTR:-} ]]; then server32 "$version"; fi
		component web "$version"
	fi
	if changed client || { { changed vnc || [ $runner = 1 ]; } && ! available "$client"; }; then
		component client "$version"
		component sonar-scanner "$version"
		component thin-client "$version"
		new_client=1
	fi
	if [ $new_client = 1 ] || changed vnc || { [ $runner = 1 ] && ! available "$vnc"; }; then
		component client-vnc "$version"
		component client-xfce "$version"
		component rac-gui "$version"
		new_vnc=1
	fi
	if [ $new_client = 1 ] || [ $runner = 1 ]; then
		vrunners "$version" "$client" ''
		build "$prefix/gitsync:$version" --build-arg BASE_IMAGE="1c-nest-build/onescript:$version" --target gitsync "$root/ci"
		jenkins "$version-vrunner" --build-arg BASE_IMAGE="$prefix/vrunner:$version"
	fi
	if [ $new_vnc = 1 ] || [ $runner = 1 ]; then
		vrunners "$version" "$vnc" -vnc
		build "$prefix/test-utils:$version" --build-arg BASE_IMAGE="$prefix/vrunner:$version-vnc" \
			--build-arg "TEST_UTILS_EXTRA_PACKAGES=${TEST_UTILS_EXTRA_PACKAGES:-}" "$root/test-utils"
	fi
}

edt() {
	local version=$1
	distr_args
	build "$prefix/edt:$version" "${distr[@]}" --build-arg EDT_VERSION="$version" "$root/edt"
	stage "1c-nest-build/edt-oscript:$version" --build-arg BASE_IMAGE="$prefix/edt:$version" "$root/onescript"
	build "$prefix/edt-vrunner:$version" --build-arg BASE_IMAGE="1c-nest-build/edt-oscript:$version" "$root/edt-vrunner"
	build "$prefix/coverage:$version" --build-arg EDT_IMAGE="$prefix/edt:$version" "$root/coverage"
	jenkins "$version-edt" --build-arg BASE_IMAGE="$prefix/edt-vrunner:$version" \
		--build-arg COVERAGE_IMAGE="$prefix/coverage:$version" --target with-coverage
	stage "1c-nest-build/edt-vnc:$version" --build-arg BASE_IMAGE="$prefix/edt:$version" "$root/vnc"
	build "$prefix/edt-desktop:$version" --build-arg BASE_IMAGE="1c-nest-build/edt-vnc:$version" \
		--build-context "display=$root/client/rootfs" "$root/edt-desktop"
	if has_mcp "$version"; then
		build "$prefix/edt-mcp:$version" --build-arg BASE_IMAGE="$prefix/edt:$version" "$root/edt-mcp"
		build "$prefix/edt-codepilot:$version" --build-arg BASE_IMAGE="$prefix/edt:$version" --build-arg PLUGIN=codepilot "$root/edt-mcp"
	fi
}

case ${1:-} in
component) component "${2:?образ}" "${3:?версия}" ;;
tools) tools ;;
executor) executor executor "${2:-3.0.2.2}" ;;
elementscript) executor elementscript "${2:-10.0.4}" ;;
server32) server32 "${2:?версия}" ;;
platform) platform "${2:?версия}" ;;
edt) edt "${2:?версия}" ;;
*)
	echo 'Использование: build.sh tools | platform <версия> | server32 <версия> | edt <версия> | executor | elementscript' >&2
	exit 1
	;;
esac
