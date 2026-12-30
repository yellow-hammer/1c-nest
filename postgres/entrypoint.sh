#!/bin/bash
set -euo pipefail
if [[ ${1:-} != postgres ]]; then exec "$@"; fi
shift
if [[ ! -s "$PGDATA/PG_VERSION" ]]; then
	password=${POSTGRES_PASSWORD_FILE:-/run/secrets/postgres}
	if [[ ! -s $password ]] || ! grep -q '[^[:space:]]' "$password"; then
		echo "Для нового кластера нужен непустой POSTGRES_PASSWORD_FILE" >&2
		exit 1
	fi
	initdb -D "$PGDATA" --locale=ru_RU.UTF-8 --encoding=UTF8 --data-checksums \
		--auth-local=peer --auth-host=scram-sha-256 --pwfile="$password"
	echo "host all all all scram-sha-256" >>"$PGDATA/pg_hba.conf"
fi
exec postgres -D "$PGDATA" -k /var/run/postgresql -c listen_addresses='*' "$@"
