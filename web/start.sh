#!/bin/bash
# Публикация базы или сервера хранилища. Без выполнения shell-команд из параметров.
set -euo pipefail
cd /run/onec-http
umask 077
echo ready >/srv/onec/health
mkdir -p publication
case ${ONEC_WEB_MODE:-base} in
	base)
		if [[ -n ${ONEC_VRD_FILE:-} ]]; then
			cp "$ONEC_VRD_FILE" publication/default.vrd
		else
			host=${ONEC_CLUSTER:-cluster}
			ref=${ONEC_IB:-demo}
			[[ $host =~ ^[A-Za-z0-9_.-]+(:[0-9]+)?$ && $ref =~ ^[[:alnum:]_.-]+$ ]] || exit 2
			cat >publication/default.vrd <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<point xmlns="http://v8.1c.ru/8.2/virtual-resource-system" base="/base" ib="Srvr=$host;Ref=$ref;" enable="true"/>
EOF
		fi
		cat >site.conf <<'EOF'
Alias /base "/run/onec-http/publication"
<Directory /run/onec-http/publication>
    Require all granted
    Options None
    SetHandler 1c-application
    ManagedApplicationDescriptor "/run/onec-http/publication/default.vrd"
</Directory>
EOF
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
	*) echo "ONEC_WEB_MODE должен быть base или storage" >&2; exit 2 ;;
esac
apache2 -f /etc/onec-httpd.conf -t
exec apache2 -f /etc/onec-httpd.conf -D FOREGROUND "$@"
