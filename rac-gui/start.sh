#!/bin/sh
set -eu
# 1c-nest-display очищает окружение после запуска x11vnc.
if [ "${RAC_ALLOW_CHANGES:-0}" = 1 ] && [ "${ONEC_NEST_VNC:-0}" = 1 ] &&
	[ -z "${VNC_PASSWORD_FILE:-}" ] && [ -z "${VNC_PASSWORD:-}" ]; then
	echo 'Для администрирования через VNC задайте пароль' >&2
	exit 1
fi
exec 1c-nest-display python3 /opt/rac-gui.py "$@"
