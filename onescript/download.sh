#!/bin/bash
# Архив OneScript 2 один и тот же для всех базовых образов. Контрольная сумма
# проверяется и при скачивании, и при повторном использовании из кэша Actions.
set -euo pipefail
version=${1:?версия OneScript}
archive=${2:?имя архива}
declare -A known=(
	[2.2.1]=314cbe7dea377d087630d3c9a0d4042b2dcc43082b6a4cb7f04ca674a0c1034f
	[2.1.0]=548dfaff7a389e7c64b7e60ca26c7e4b086de83fe3b67f4b9059bb036f8508fc
)
sha=${ONESCRIPT_SHA256:-${known[$version]:-}}
if [ -z "$sha" ]; then
	echo "Для OneScript $version нужна контрольная сумма ONESCRIPT_SHA256" >&2
	exit 1
fi
if [ ! -f "$archive" ]; then
	curl --connect-timeout 15 --retry 4 --max-time 300 -fsSL -o "$archive" \
		"https://oscript.io/downloads/${version//./_}/OneScript-$version-linux-x64.zip"
fi
echo "$sha  $archive" | sha256sum -c -
