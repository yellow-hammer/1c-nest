#!/bin/bash
# Публикация базы или сервера хранилища. Без выполнения shell-команд из параметров.
set -euo pipefail
cd /run/onec-http
umask 077
echo ready >/srv/onec/health
mkdir -p publication
publish_base() {
	local path=$1 file=$2 ref=$3 host=${ONEC_CLUSTER:-cluster}
	mkdir -p "publication/$path"
	if [[ -n $file ]]; then
		test -s "$file"
		cp "$file" "publication/$path/default.vrd"
	else
		[[ $host =~ ^[A-Za-z0-9_.-]+(:[0-9]+)?$ && $ref =~ ^[[:alnum:]_.-]+$ ]] || exit 2
		cat >"publication/$path/default.vrd" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<point xmlns="http://v8.1c.ru/8.2/virtual-resource-system" base="/$path" ib="Srvr=$host;Ref=$ref;" enable="true"/>
EOF
	fi
	cat >>site.conf <<EOF
Alias /$path "/run/onec-http/publication/$path"
<Directory /run/onec-http/publication/$path>
    Require all granted
    Options None
    SetHandler 1c-application
    ManagedApplicationDescriptor "/run/onec-http/publication/$path/default.vrd"
</Directory>
EOF
}
: >site.conf
case ${ONEC_WEB_MODE:-base} in
	base)
		publish_base base "${ONEC_VRD_FILE:-}" "${ONEC_IB:-demo}"
		;;
	dual)
		publish_base client "${ONEC_VRD_FILE:-}" "${ONEC_IB:-demo}"
		publish_base api "${ONEC_API_VRD_FILE:-}" "${ONEC_API_IB:-${ONEC_IB:-demo}}"
		;;
	storage)
		host=${CRSERVER:-storage:1542}
		[[ $host =~ ^[A-Za-z0-9_.-]+:[0-9]+$ ]] || exit 2
		printf '<repository connectString="tcp://%s"/>\n' "$host" >publication/repo.1ccr
		cat >site.conf <<'EOF'
Alias /repo "/run/onec-http/publication"
<Directory /run/onec-http/publication>
    Require all granted
    Options None
    SetHandler 1cws-process
</Directory>
EOF
		;;
	*) echo "ONEC_WEB_MODE должен быть base, dual или storage" >&2; exit 2 ;;
esac
apache2 -f /etc/onec-httpd.conf -t
exec apache2 -f /etc/onec-httpd.conf -D FOREGROUND "$@"
