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
# shellcheck source=scripts/release.sh
source "$root/scripts/release.sh"
prefix=${IMAGE_PREFIX:-1c-nest}
target=${RELEASE_TARGET:-}
package=${target%:*}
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
	if [[ -z $target || ${tag##*/} == "$target" ]]; then echo "$tag"; fi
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
	if [[ -z $target || $target == *-s6 ]]; then
		build "$prefix/jenkins:$tag-s6" --target swarm --build-arg BASE_IMAGE="$prefix/jenkins:$tag" "$root/s6-overlay"
	fi
}

full_agent() {
	local version=$1 edt_version=2026.1.3
	local edt_image=${EDT_IMAGE:-$prefix/edt:$edt_version}
	# Нужны только две библиотеки из EDT. В новом форке образа ещё может не быть.
	if [[ -z ${EDT_IMAGE:-} ]] && ! available "$edt_image"; then
		local distr=() DISTR=${EDT_DISTR:-} ONEC_DOWNLOADER=yard
		distr_args
		edt_image=1c-nest-build/agent-edt
		stage "$edt_image" "${distr[@]}" --build-arg EDT_VERSION="$edt_version" "$root/edt"
	fi
	stage 1c-nest-build/agent-coverage --build-arg EDT_IMAGE="$edt_image" "$root/coverage"
	jenkins "$version-full" --build-arg BASE_IMAGE="$prefix/test-utils:$version" \
		--build-arg COVERAGE_IMAGE=1c-nest-build/agent-coverage --target full
}

tools() {
	if [[ -z $target || $target == onescript:$onescript || $package == gitsync || ( -z ${DOWNLOADER_IMAGE:-} && " ci downloader jenkins oscript-utils " == *" $package "* ) ]]; then
		build "$prefix/onescript:$onescript" "$root/onescript"
	fi
	if [[ -z $target || $target == onescript:$onescript_legacy ]]; then
		build "$prefix/onescript:$onescript_legacy" --build-arg ONESCRIPT_VERSION="$onescript_legacy" "$root/onescript"
	fi
	if [[ -z $target || " ci downloader jenkins oscript-utils " == *" $package "* ]]; then
		if [[ -n ${DOWNLOADER_IMAGE:-} ]]; then
			docker tag "$DOWNLOADER_IMAGE" "$prefix/downloader:latest"
			if [[ -z $target || $package == downloader ]]; then echo "$prefix/downloader:latest"; fi
		else
			build "$prefix/downloader:latest" --build-arg BASE_IMAGE="$prefix/onescript:$onescript" "$root/downloader"
		fi
		if [[ $package != downloader ]]; then
			build "$prefix/ci:$onescript" --build-arg BASE_IMAGE="$prefix/downloader:latest" "$root/ci"
		fi
	fi
	if [[ -z $target || $package == gitsync ]]; then
		build "$prefix/gitsync:3.9.2" --build-arg BASE_IMAGE="$prefix/onescript:$onescript" --target gitsync "$root/ci"
	fi
	for jdk in 17 21; do
		[[ -z $target || $target == jdk:"$jdk" ]] || continue
		build "$prefix/jdk:$jdk" --build-arg OPENJDK_VERSION="$jdk" "$root/jdk"
	done
	if [[ -z $target || $target == jdk:25 ]]; then build "$prefix/jdk:25" --target jdk "$root/sonar-scanner"; fi
	if [[ -z $target || $package == s6-overlay ]]; then build "$prefix/s6-overlay:3.2.3.2" "$root/s6-overlay"; fi
	if [[ -z $target || $package == mcp-http ]]; then build "$prefix/mcp-http:1" "$root/mcp-http"; fi
	if [[ -z $target || $package == oscript-utils ]]; then
		stage 1c-nest-build/ci-runner --build-arg BASE_IMAGE="$prefix/ci:$onescript" "$root/vrunner"
		build "$prefix/oscript-utils:$onescript" --target tools --build-arg BASE_IMAGE=1c-nest-build/ci-runner "$root/test-utils"
	fi
	if [[ -z $target || $package == jenkins ]]; then jenkins "$onescript" --build-arg BASE_IMAGE="$prefix/ci:$onescript"; fi
	if [[ -z $target || $package == postgres ]]; then build "$prefix/postgres:17.11" "$root/postgres"; fi
	[[ -z $target || $package == executor ]] || return 0
	if [[ -n ${DEV1C_EXECUTOR_API_KEY:-} || -n ${EXECUTOR_DISTR:-} ]]; then
		executor executor "${EXECUTOR_VERSION:-3.0.2.2}"
	else
		echo "Для сборки Исполнителя задайте DEV1C_EXECUTOR_API_KEY или EXECUTOR_DISTR" >&2
	fi
}

# vanessa-runner 3 и 2 поверх образа $2; $3 дописывается к тегам
vrunners() {
	local version=$1 base=$2 suffix=$3
	if [[ $target != *-vrunner2* ]]; then
		stage "1c-nest-build/onescript:$version$suffix" --build-arg BASE_IMAGE="$base" "$root/onescript"
		build "$prefix/vrunner:$version$suffix" \
			--build-arg BASE_IMAGE="1c-nest-build/onescript:$version$suffix" "$root/vrunner"
		[[ -z $target ]] || return 0
	fi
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
	sonar-scanner)
		local scanner=${SONAR_SCANNER_VERSION:-} args=() suffix=
		if [[ $target == sonar-scanner:*-scanner-* ]]; then scanner=${target##*-scanner-}; fi
		if [[ -n $scanner ]]; then
			scanner_version "$scanner" || { echo 'Неверная версия SONAR_SCANNER_VERSION' >&2; exit 2; }
			suffix="-scanner-$scanner"
			case $scanner in
				12.1.0.3233_8.0.1) scanner+=@sha256:23ca0f137965d9dff2198074043fd48d386280bc5d0ccac8c8349cea4cf096a9 ;;
				12.5.0.4351_8.5.0) scanner+=@sha256:8bb84373f00346f9a579adb7ccb2999f8cd050ab7167fa9ae08a16069de03c84 ;;
			esac
			args+=(--build-arg SONAR_SCANNER_VERSION="$scanner")
		fi
		build "$prefix/sonar-scanner:$version$suffix" "${args[@]}" --build-arg BASE_IMAGE="$client" --build-arg ONEC_VERSION="$version" "$root/sonar-scanner" ;;
	client-vnc) build "$vnc" --build-arg BASE_IMAGE="$client" "$root/vnc" ;;
	client-xfce) build "$prefix/client-xfce:$version" --build-arg BASE_IMAGE="$vnc" --target desktop "$root/s6-overlay" ;;
	rac-gui) build "$prefix/rac-gui:$version" --build-arg BASE_IMAGE="$vnc" "$root/rac-gui" ;;
	*) echo "Неизвестный образ: $name" >&2; exit 2 ;;
	esac
}

single_platform() {
	local version=$1
	case $package in
		server32) server32 "$version"; return ;;
		server|web)
			component server "$version"
			if [[ $package == web ]]; then component web "$version"; fi
			return ;;
		thin-client) component thin-client "$version"; return ;;
	esac
	component client "$version"
	case $package in
		platform) return ;;
		sonar-scanner) component sonar-scanner "$version"; return ;;
		gitsync)
			stage 1c-nest-build/git-oscript --build-arg BASE_IMAGE="$prefix/platform:$version" "$root/onescript"
			build "$prefix/gitsync:$version" --build-arg BASE_IMAGE=1c-nest-build/git-oscript --target gitsync "$root/ci"
			return ;;
	esac
	if [[ $package == vrunner && $target != *-vnc || $target == jenkins:*-vrunner* ]]; then
		vrunners "$version" "$prefix/platform:$version" ''
		if [[ $package == jenkins ]]; then jenkins "$version-vrunner" --build-arg BASE_IMAGE="$prefix/vrunner:$version"; fi
		return
	fi
	component client-vnc "$version"
	case $package in
		client-vnc) return ;;
		client-xfce|rac-gui) component "$package" "$version"; return ;;
	esac
	vrunners "$version" "$prefix/client-vnc:$version" -vnc
	if [[ $package != vrunner ]]; then test_tools "$version"; fi
}

test_tools() {
	local version=$1
	build "$prefix/test-utils:$version" --build-arg BASE_IMAGE="$prefix/vrunner:$version-vnc" \
		--build-arg "TEST_UTILS_EXTRA_PACKAGES=${TEST_UTILS_EXTRA_PACKAGES:-}" "$root/test-utils"
	if [[ $package == jenkins || ( -z $target && ${BUILD_JENKINS_FULL:-false} == true ) ]]; then full_agent "$version"; fi
}

platform() {
	local version=$1
	if [[ -n $target ]]; then single_platform "$version"; return; fi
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
		test_tools "$version"
	fi
}

edt() {
	local version=$1
	distr_args
	build "$prefix/edt:$version" "${distr[@]}" --build-arg EDT_VERSION="$version" "$root/edt"
	if [[ -z $target || $package == edt-vrunner || $package == jenkins ]]; then
		stage "1c-nest-build/edt-oscript:$version" --build-arg BASE_IMAGE="$prefix/edt:$version" "$root/onescript"
		build "$prefix/edt-vrunner:$version" --build-arg BASE_IMAGE="1c-nest-build/edt-oscript:$version" "$root/edt-vrunner"
	fi
	if [[ -z $target || $package == coverage || $package == jenkins ]]; then
		build "$prefix/coverage:$version" --build-arg EDT_IMAGE="$prefix/edt:$version" "$root/coverage"
	fi
	if [[ -z $target || $package == jenkins ]]; then
		jenkins "$version-edt" --build-arg BASE_IMAGE="$prefix/edt-vrunner:$version" \
			--build-arg COVERAGE_IMAGE="$prefix/coverage:$version" --target with-coverage
	fi
	if [[ -z $target || $package == edt-desktop ]]; then
		stage "1c-nest-build/edt-vnc:$version" --build-arg BASE_IMAGE="$prefix/edt:$version" "$root/vnc"
		build "$prefix/edt-desktop:$version" --build-arg BASE_IMAGE="1c-nest-build/edt-vnc:$version" \
			--build-context "display=$root/client/rootfs" "$root/edt-desktop"
	fi
	if has_mcp "$version"; then
		if [[ -z $target || $package == edt-mcp ]]; then
			build "$prefix/edt-mcp:$version" --build-arg BASE_IMAGE="$prefix/edt:$version" "$root/edt-mcp"
		fi
		if [[ -z $target || $package == edt-codepilot ]]; then
			build "$prefix/edt-codepilot:$version" --build-arg BASE_IMAGE="$prefix/edt:$version" --build-arg PLUGIN=codepilot "$root/edt-mcp"
		fi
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
