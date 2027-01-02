#!/bin/bash
# Тег nest/<пакет>/<тег образа>. Разбираем заново и при планировании, и перед push.
release_from_main() {
	local ref=$1 head main tagged
	[[ $ref =~ ^refs/tags/nest/[a-z0-9-]+/[0-9a-zA-Z_.-]{1,128}$ ]] || return 1
	head=$(git rev-parse --verify HEAD) || return 1
	main=$(git rev-parse --verify refs/remotes/origin/main) || return 1
	tagged=$(git rev-parse --verify "$ref^{commit}") || return 1
	[[ $head == "$main" && $head == "$tagged" ]] || {
		echo "Для выпуска укажите тег текущего коммита main" >&2
		return 1
	}
}

scanner_version() {
	[[ $1 =~ ^[0-9]+(\.[0-9]+){3}_[0-9]+(\.[0-9]+){2}$ ]]
}

release_plan() {
	local ref=$1 package tag suffix
	package=${ref%/*}
	package=${package##*/}
	tag=${ref##*/}
	[[ $tag != *-preview* || $tag =~ ^8\.5\.4\.[0-9]+-preview(-|$) ]] || return 1
	tag=${tag/-preview/}
	release="$package:$tag"
	platform=-
	edt=-
	case "$release" in
		onescript:2.2.1|onescript:1.9.4|downloader:latest|ci:2.2.1|gitsync:3.9.2|jdk:17|jdk:21|jdk:25|\
		s6-overlay:3.2.3.2|mcp-http:1|oscript-utils:2.2.1|postgres:17.11|executor:3.0.2.2|jenkins:2.2.1|jenkins:2.2.1-s6)
			return 0 ;;
	esac
	if [[ $tag =~ ^(20[0-9]{2}\.[0-9]+\.[0-9]+)(.*)$ ]]; then
		edt=${BASH_REMATCH[1]}
		suffix=${BASH_REMATCH[2]}
		case "$package:$suffix" in
			edt:|coverage:|edt-desktop:|edt-vrunner:|jenkins:-edt|jenkins:-edt-s6) ;;
			edt-mcp:|edt-codepilot:) has_mcp "$edt" || return 1 ;;
			*) return 1 ;;
		esac
	elif [[ $tag =~ ^(8\.[35]\.[0-9]+\.[0-9]+)(.*)$ ]]; then
		platform=${BASH_REMATCH[1]}
		suffix=${BASH_REMATCH[2]}
		case "$package:$suffix" in
			server:|platform:|web:|thin-client:|client-vnc:|client-xfce:|rac-gui:|gitsync:|test-utils:|sonar-scanner:|\
			vrunner:|vrunner:-vnc|vrunner:-vrunner2|vrunner:-vrunner2-vnc|jenkins:-vrunner|jenkins:-vrunner-s6|jenkins:-full|jenkins:-full-s6) ;;
			server32:) [[ $platform == 8.3.* ]] || return 1 ;;
			sonar-scanner:-scanner-*) scanner_version "${suffix#-scanner-}" || return 1 ;;
			*) return 1 ;;
		esac
	else
		return 1
	fi
}
