#!/bin/bash
set -eu
mode=${1:-inbound}
if [[ $# -gt 0 ]]; then shift; fi
case "$mode" in
	inbound) jar=agent ;;
	swarm) jar=swarm ;;
	*) echo "Режим агента: inbound или swarm" >&2; exit 2 ;;
esac
run=(java -jar "/opt/jenkins/$jar.jar")
case ${1:-} in -help|-version) exec "${run[@]}" "$@" ;; esac
: "${JENKINS_URL:?Не задан адрес Jenkins}"
if [[ ${ONEC_AGENT_FULL:-0} == 1 && ${ONEC_NEST_VNC:-0} == 1 ]]; then
	[[ -s ${VNC_PASSWORD_FILE:-} ]] || { echo 'Для VNC агента нужен VNC_PASSWORD_FILE' >&2; exit 2; }
	run=(1c-nest-display "${run[@]}")
fi
secret=${JENKINS_SECRET_FILE:-/run/secrets/jenkins}
if [[ $mode == swarm ]]; then
	exec "${run[@]}" -url "$JENKINS_URL" -username "${JENKINS_USER:?Нужен пользователь Jenkins}" \
		-passwordFile "$secret" -fsroot "$AGENT_WORKDIR" "$@"
fi
# Kubernetes plugin задаёт параметры через окружение. Вне него читаем файл.
if [[ -n ${JENKINS_SECRET:-} ]]; then
	umask 077
	secret=$(mktemp)
	printf %s "$JENKINS_SECRET" >"$secret"
	unset JENKINS_SECRET
fi
test -s "$secret"
exec "${run[@]}" -url "$JENKINS_URL" -name "${JENKINS_AGENT_NAME:?Нет имени агента}" \
	-secret "@$secret" -workDir "$AGENT_WORKDIR" "$@"
