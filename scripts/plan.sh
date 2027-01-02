#!/bin/bash
# План сборки в CI: какие кубики и версии собирать и публиковать ли.
# Переменные среды:
#   EVENT             событие: workflow_dispatch, schedule, push, pull_request
#   REF               ветка запуска или refs/tags/nest/<пакет>/<тег образа>
#   PLATFORM, EDT     линейки или точные версии через пробел; пусто - из versions.json, "-" - не собирать
#   ONEC_PREVIEW      включить ознакомительные версии платформы в ручную проверку без публикации
#   TOOLS             собирать ли onescript и downloader при workflow_dispatch
#   PUBLISH           публиковать ли при workflow_dispatch; публикуются только образы из main
#   NEW_ONLY          true - пропустить версии, которые уже опубликованы (по расписанию всегда);
#                     нужен вход в ghcr.io
#   BASE, HEAD        коммиты запроса на слияние: собираются изменённые кубики и то, что на них построено.
#                     Для push BASE - коммит последней успешной публикации (нужен gh с GH_TOKEN)
#   DOWNLOADER_IMAGE  образ загрузчика для поиска сборок линеек, учётная запись в ONEC_LOGIN и ONEC_PASSWORD
# В $GITHUB_OUTPUT: changed (кубики через пробел или all), tools, platform и edt (JSON-массивы
# {version, line}), publish.
set -euo pipefail
shopt -s inherit_errexit

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
# shellcheck source=scripts/registry.sh
source scripts/registry.sh
# shellcheck source=scripts/compat.sh
source scripts/compat.sh
# shellcheck source=scripts/release.sh
source scripts/release.sh
check_registry "$EVENT" "${REF:-}"

last_published() {
	local sha
	sha=$(gh run list -R "$GITHUB_REPOSITORY" --workflow images.yml --branch main --event push \
		--status success --limit 1 --json headSha --jq '.[0].headSha // ""' 2>/dev/null) || return 0
	if [ -n "$sha" ] && git merge-base --is-ancestor "$sha" "${HEAD:-HEAD}" 2>/dev/null; then
		echo "$sha"
	fi
}

# Изменённые кубики через пробел; без базы и при изменении общих файлов - all
affected() {
	local files file cubes=()
	if [ -z "${BASE:-}" ] || ! files=$(git -c core.quotePath=false diff --name-only "$BASE...${HEAD:-HEAD}" 2>/dev/null); then
		echo all
		return
	fi
	while IFS= read -r file; do
		case $file in
		tests/kind.sh | tests/catalog.py) echo all; return ;;
		deploy/helm/*)
			if [[ $EVENT == pull_request ]]; then cubes+=(helm); fi
			;;
		s6-overlay/*) echo all; return ;;
		jdk/*) cubes+=(ci) ;;
		ci/*) cubes+=(ci vrunner) ;;
		mcp-http/* | tests/mcp-http.* | deploy/compose.mcp.yaml) cubes+=(ci edt) ;;
		deploy/config/* | deploy/compose.*.yaml) echo all; return ;;
		rac-gui/*) cubes+=(vnc) ;;
		test-utils/*) cubes+=(vrunner ci) ;;
		web/*) cubes+=(server) ;;
		sonar-scanner/*) cubes+=(client ci) ;;
		coverage/*) cubes+=(edt vrunner) ;;
		edt-vrunner/* | edt-mcp/* | edt-desktop/*) cubes+=(edt) ;;
		postgres/* | executor/*) cubes+=(ci) ;;
		jenkins/*) echo all; return ;;
		server/* | client/* | vnc/* | onescript/* | downloader/* | vrunner/* | edt/*) cubes+=("${file%%/*}") ;;
		tests/fixtures/*) cubes+=(edt) ;;
		scripts/* | tests/smoke.sh | tests/stack.sh | tests/rac.py | compose.yaml | versions.json | .github/workflows/images.yml | .github/actions/cache-onescript/* | .github/actions/load-downloader/*)
			echo all
			return
			;;
		esac
	done <<<"$files"
	[ ${#cubes[@]} -eq 0 ] || printf '%s\n' "${cubes[@]}" | sort -u | paste -sd ' '
}

has() {
	[[ " $changed " == *" all "* ]] && return 0
	local cube
	for cube in "$@"; do
		[[ " $changed " == *" $cube "* ]] && return 0
	done
	return 1
}

# Прерванная отправка может оставить произвольную часть тегов, включая алиасы линейки.
published() {
	local kind=$1 version=$2 line=$3 suffix=$4 prefix name tag ref manifest exact_manifest plugin mirror
	local -a names
	prefix="ghcr.io/${GITHUB_REPOSITORY,,}"
	case $kind in
	platform) names=(server web platform client-vnc client-xfce gitsync thin-client rac-gui test-utils sonar-scanner jenkins:-vrunner jenkins:-vrunner-s6 vrunner vrunner:-vnc vrunner:-vrunner2 vrunner:-vrunner2-vnc)
		names+=(jenkins:-full jenkins:-full-s6)
		if [[ $version == 8.3.27.* ]]; then names+=(server32 sonar-scanner:-scanner-12.5.0.4351_8.5.0); fi
		;;
	edt)
		names=(edt edt-vrunner edt-desktop coverage jenkins:-edt jenkins:-edt-s6)
		if has_mcp "$version"; then names+=(edt-mcp edt-codepilot); fi
		;;
	esac
	for name in "${names[@]}"; do
		plugin=$(plugin_version "${name%:*}" "$version")
		for tag in "$version" "$line"; do
			[ -n "$tag" ] || continue
			ref="$prefix/${name%:*}:$tag$suffix"
			if [[ $name == *:* ]]; then ref+="${name#*:}"; fi
			manifest=$(docker manifest inspect "$ref" 2>/dev/null) || return 1
			if [[ ${DOCKERHUB_MODE:-off} == all ]]; then
				mirror="docker.io/$DOCKERHUB_NAMESPACE/${ref##*/}"
				[[ $(docker manifest inspect "$mirror" 2>/dev/null) == "$manifest" ]] || return 1
				if [[ -n $plugin ]]; then
					[[ $(docker manifest inspect "${mirror}_$plugin" 2>/dev/null) == "$manifest" ]] || return 1
				fi
			fi
			if [[ -n $plugin ]]; then
				local pinned
				pinned=$(docker manifest inspect "${ref}_$plugin" 2>/dev/null) || return 1
				[[ $pinned == "$manifest" ]] || return 1
			fi
			if [ "$tag" = "$version" ]; then
				exact_manifest=$manifest
			elif [ "$manifest" != "$exact_manifest" ]; then
				return 1
			fi
		done
	done
}

# $1 - platform или edt, $2 - запрошенное; печатает JSON-массив {version, line}
resolve() {
	local kind=$1 requested=$2 exact series item version line suffix result='[]'
	case $kind in
	platform) series='^[0-9]+\.[0-9]+\.[0-9]+$'; exact='^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' ;;
	edt) series='^[0-9]{4}\.[0-9]+$'; exact='^[0-9]{4}\.[0-9]+\.[0-9]+$' ;;
	esac
	if [ -z "$requested" ]; then
		requested=$(jq -r --arg kind "$kind" '.[$kind] | join(" ")' versions.json)
	fi
	[ "$requested" = - ] && requested=
	set -f
	for item in $requested; do
		suffix=
		if [[ $kind == platform && $item =~ ^8\.5\.4(\.[0-9]+)?$ && ${ONEC_PREVIEW:-} != true ]]; then
			version=$(docker run --rm -e ONEC_LOGIN -e ONEC_PASSWORD "${DOWNLOADER_IMAGE:?}" matrix platform "$item")
			if [[ $version == *-preview ]]; then
				version=${version%-preview}
				suffix=-preview
			fi
			[[ $version =~ $exact && ${version%.*} == 8.5.4 ]] || return 1
			line=
			if [[ $item == 8.5.4 ]]; then line=$item; else [[ $item == "$version" ]] || return 1; fi
		elif [[ $item =~ $exact ]]; then
			version=$item
			line=
		elif [[ $item =~ $series ]]; then
			version=$(docker run --rm -e ONEC_PREVIEW -e ONEC_LOGIN -e ONEC_PASSWORD "${DOWNLOADER_IMAGE:?}" latest "$kind" "$item")
			line=$item
			if ! [[ $version =~ $exact && ${version%.*} == "$line" ]]; then
				echo "Ошибка определения сборки $kind $line" >&2
				return 1
			fi
		else
			echo "Неверная версия $kind: $item" >&2
			return 1
		fi
		if [ "$new_only" = true ] && published "$kind" "$version" "$line" "$suffix"; then
			echo "$kind $item: $version уже опубликована" >&2
			continue
		fi
		echo "$kind $item: $version$suffix" >&2
		result=$(jq -c --arg v "$version" --arg l "$line" --arg s "$suffix" '
			if any(.[]; .version == $v) then map(if .version == $v and $l != "" then .line = $l else . end)
			else . + [{version: $v, line: $l} + (if $s == "" then {} else {preview:true} end)] end' <<<"$result")
	done
	echo "$result"
}

platform=${PLATFORM:-}
edt=${EDT:-}
changed=all
release=
tools=false
publish=false
new_only=${NEW_ONLY:-false}
if [ "${ONEC_PREVIEW:-}" = true ]; then
	if [[ $EVENT != workflow_dispatch || ${PUBLISH:-} == true || $new_only == true || -z $platform || $platform == - ]]; then
		echo 'Для проверки ознакомительных версий укажите платформу и отключите publish и new_only' >&2
		exit 1
	fi
	edt=${edt:--}
	echo '::notice::Проверяем платформу с учётом ознакомительных версий без публикации'
fi
case $EVENT in
schedule)
	[ "${REF:-}" != refs/heads/main ] || publish=true
	new_only=true
	;;
workflow_dispatch)
	tools=${TOOLS:-false}
	if [[ -n ${SONAR_SCANNER_VERSION:-} ]]; then
		scanner_version "$SONAR_SCANNER_VERSION" && [[ $platform =~ ^8\.[35]\.[0-9]+\.[0-9]+$ && $new_only != true && $tools != true && ( -z $edt || $edt == - ) ]] || {
			echo 'Для отдельного SonarScanner укажите полную версию платформы и отключите tools, edt и new_only' >&2
			exit 1
		}
		edt=-
		changed=release
		release="sonar-scanner:$platform-scanner-$SONAR_SCANNER_VERSION"
	fi
	if [ "${PUBLISH:-false}" = true ]; then
		if [ "${REF:-}" = refs/heads/main ]; then
			publish=true
		else
			echo '::notice::Публикуются только образы из main, эта сборка только проверяется'
		fi
	fi
	;;
push)
	if [[ $REF == refs/tags/* ]]; then
		if ! release_from_main "$REF" || ! release_plan "$REF"; then
			echo 'Недопустимый тег выпуска' >&2
			exit 1
		fi
		changed=release
		if [[ $platform == - && $edt == - ]]; then tools=true; fi
		publish=true
	else
		[ "$REF" = refs/heads/main ] && publish=true
		BASE=$(last_published)
	fi
	;;
esac
if [[ $EVENT == pull_request || ( $EVENT == push && -z $release ) ]]; then
	changed=$(affected)
	if [[ $changed == helm ]]; then
		# Для проверки одного чарта достаточно стенда на 8.3.27.
		changed=all
		platform=8.3.27
		edt=-
	else
		if has helm; then changed=all; fi
		has ci onescript downloader vrunner && tools=true
		has server client vnc onescript vrunner downloader || platform=-
		has edt onescript vnc client downloader || edt=-
		if has downloader; then changed=all; fi
	fi
fi
echo "Кубики: ${changed:-нет}" >&2

platform=$(resolve platform "$platform")
edt=$(resolve edt "$edt")
if [[ $EVENT == push && -n $release ]]; then
	if [[ $REF == *-preview* ]]; then
		[[ $platform == *'"preview":true'* ]] || exit 1
	elif [[ $platform == *'"preview":true'* ]]; then
		echo 'Для этой сборки нужен суффикс -preview' >&2
		exit 1
	fi
fi
{
	echo "release=$release"
	echo "changed=$changed"
	echo "tools=$tools"
	echo "platform=$platform"
	echo "edt=$edt"
	echo "publish=$publish"
} >>"${GITHUB_OUTPUT:-/dev/stdout}"
