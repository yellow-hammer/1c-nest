#!/bin/bash
# Одинаковые условия для сборки и проверки полноты опубликованных тегов.
has_mcp() {
	[[ $1 == 2026.1.* || ( $1 =~ ^2025\.2\.([0-9]+)$ && ${BASH_REMATCH[1]} -ge 3 ) ]]
}

# Дополнительный тег для воспроизводимой пары EDT и плагина.
plugin_version() {
	local key dir=edt-mcp
	case "$1:$2" in
		edt-mcp:2025.2.*) key=ditrix-2025 ;;
		edt-mcp:*) key=ditrix ;;
		edt-codepilot:*) key=codepilot ;;
		edt-desktop:2023.*) key=editing-2023; dir=edt-desktop ;;
		edt-desktop:2026.1.*) key=editing-2026; dir=edt-desktop ;;
		edt-desktop:*) key=editing; dir=edt-desktop ;;
		*) return 0 ;;
	esac
	awk -v key="$key" '$1 == key { print $2; found++ } END { exit found != 1 }' \
		"$(dirname "${BASH_SOURCE[0]}")/../$dir/plugins.lock"
}
