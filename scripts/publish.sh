#!/bin/bash
# Публикация в GHCR и при необходимости Docker Hub либо отдельно в приватный реестр.
#   publish.sh <файл со списком образов от build.sh> [<версия> <линейка>]
# С линейкой каждый образ получает и её тег: vrunner:8.3.27.2342-vnc -> vrunner:8.3.27-vnc.
# Пакеты onescript, downloader и ci открытые: в их образах не должно быть файлов 1С.
# Остальные пакеты перед отправкой проверяются: без входа они должны быть недоступны,
# иначе образы с платформой 1С стали бы публичными.
set -euo pipefail
shopt -s inherit_errexit

if [ "${ONEC_PREVIEW:-}" = true ]; then
	echo 'Проверочные сборки с ONEC_PREVIEW=true не публикуются' >&2
	exit 1
fi
if [[ ${GITHUB_EVENT_NAME:-} == pull_request || ( ${GITHUB_REF:-} != refs/heads/main && ${GITHUB_REF:-} != refs/tags/nest/* ) ]]; then
	echo 'Публикация разрешена только из main или по тегу выпуска' >&2
	exit 1
fi
# shellcheck source=scripts/registry.sh
source "$(dirname "$0")/registry.sh"
# shellcheck source=scripts/compat.sh
source "$(dirname "$0")/compat.sh"
# shellcheck source=scripts/release.sh
source "$(dirname "$0")/release.sh"
check_registry "$GITHUB_EVENT_NAME" "$GITHUB_REF"
list=${1:?файл со списком образов}
version=${2:-}
line=${3:-}
public=' onescript downloader ci '
mapfile -t images <"$list"
[ "${#images[@]}" -gt 0 ] || exit 1
if [[ $GITHUB_REF == refs/tags/* ]]; then
	[[ $GITHUB_EVENT_NAME == push && -z $line && ${#images[@]} == 1 ]] || exit 1
	release_from_main "$GITHUB_REF"
	release_plan "$GITHUB_REF"
	[[ ${images[0]##*/} == "$release" ]] || exit 1
	if [[ $GITHUB_REF == *-preview* ]]; then
		[[ ${MATRIX_PREVIEW:-} == true ]] || exit 1
	else
		[[ ${MATRIX_PREVIEW:-} != true ]] || exit 1
	fi
fi
for image in "${images[@]}"; do
	[[ $image == "ghcr.io/${GITHUB_REPOSITORY,,}/"* && ${image#ghcr.io/*/*/} =~ ^[a-z0-9-]+:[a-zA-Z0-9._-]+$ ]] || { echo "Чужой реестр или пакет: $image" >&2; exit 1; }
	if [ -n "$line" ]; then
		[[ $line == "${version%.*}" && ${image##*:} == "$version"* ]] || exit 1
	fi
done

if [[ ${MATRIX_PREVIEW:-} == true ]]; then
	[[ $version =~ ^8\.5\.4\.[0-9]+$ ]] || exit 1
	for i in "${!images[@]}"; do
		src=${images[i]}
		[[ $src == *:"$version" || $src == *:"$version"-* ]] || exit 1
		images[i]=${src/":$version"/":$version-preview"}
		docker tag "$src" "${images[i]}"
	done
fi

is_public() {
	[[ $public == *" ${1##*/} "* ]]
}

if [[ ${EXTERNAL:-false} == true ]]; then
	public=''
	for i in "${!images[@]}"; do
		src=${images[i]}
		images[i]="$NEST_REGISTRY/${src##*/}"
		docker tag "$src" "${images[i]}"
	done
elif [[ ${DOCKERHUB_MODE:-off} != off ]]; then
	# Обе площадки получают один и тот же уже проверенный образ.
	for src in "${images[@]}"; do
		if [[ $DOCKERHUB_MODE == public ]] && ! is_public "${src%:*}"; then continue; fi
		mirror="docker.io/$DOCKERHUB_NAMESPACE/${src##*/}"
		docker tag "$src" "$mirror"
		images+=("$mirror")
	done
fi

# Код ответа ghcr.io на анонимный запрос к пакету: 200 - открыт, 401 и 403 - закрыт
anonymous() {
	curl -s -o /dev/null -w '%{http_code}' "https://ghcr.io/token?scope=repository:${1#ghcr.io/}:pull&service=ghcr.io" || true
}

private_or_die() {
	local repo=$1 code
	printf 'FROM scratch\nLABEL org.opencontainers.image.source=%s\nCOPY <<EOF /visibility-check\nno 1C content\nEOF\n' \
		"${IMAGE_SOURCE:?}" | docker build -q -t "$repo:visibility-check" - >/dev/null
	docker push -q "$repo:visibility-check" >/dev/null
	if [[ ${EXTERNAL:-false} == true || $repo == docker.io/* ]]; then
		verify_private "$repo:visibility-check"
		return
	fi
	for try in 1 2 3; do
		code=$(anonymous "$repo")
		case $code in
		401 | 403)
			echo "${repo#ghcr.io/}: без входа недоступен"
			return 0
			;;
		200)
			echo "::error::Пакет ${repo#ghcr.io/} доступен без входа, публикация остановлена"
			exit 1
			;;
		esac
		sleep $((try * 10))
	done
	echo "::error::Доступность пакета ${repo#ghcr.io/} без входа не проверилась (ответ $code), публикация остановлена"
	exit 1
}

no_1c_or_die() {
	local image=$1
	if ! docker run --rm --entrypoint /bin/sh "$image" -c 'test ! -e /opt/1cv8 && test ! -e /opt/1C && test ! -e /distr'; then
		echo "::error::В открытом образе $image есть файлы 1С, публикация остановлена"
		exit 1
	fi
}

repos=$(printf '%s\n' "${images[@]}" | sed 's/:[^:/]*$//' | sort -u)
for repo in $repos; do
	if ! is_public "$repo"; then
		private_or_die "$repo"
	fi
done
for image in "${images[@]}"; do
	if is_public "${image%:*}"; then
		no_1c_or_die "$image"
	fi
done

push_tag() {
	local ref=$1 plugin
	docker push -q "$ref"
	plugin=$(plugin_version "${repo##*/}" "$version")
	if [[ -n $plugin ]]; then
		docker tag "$ref" "${ref}_$plugin"
		docker push -q "${ref}_$plugin"
	fi
}

for image in "${images[@]}"; do
	repo=${image%:*}
	push_tag "$image"
	if [ -n "$line" ]; then
		tag=${image##*:}
		alias="${image%:*}:$line${tag#"$version"}"
		docker tag "$image" "$alias"
		push_tag "$alias"
	fi
done

for repo in $repos; do
	if [[ $repo == ghcr.io/* ]] && is_public "$repo" && [ "$(anonymous "$repo")" != 200 ]; then
		echo "${repo#ghcr.io/}: пакет доступен по правам организации"
	fi
done
