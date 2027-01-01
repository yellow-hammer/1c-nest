#!/bin/sh
set -eu
# До запуска s6 в окружение дочерних служб не должен попасть пароль.
if [ -n "${VNC_PASSWORD_FILE:-}" ]; then VNC_PASSWORD=$(cat "$VNC_PASSWORD_FILE"); fi
: "${VNC_PASSWORD:?Для XFCE нужен VNC_PASSWORD_FILE или VNC_PASSWORD}"
umask 077
install -d -m 700 -o usr1cv8 -g grp1cv8 /run/desktop
x11vnc -storepasswd "$VNC_PASSWORD" /run/desktop/password >/dev/null 2>&1
chown usr1cv8:grp1cv8 /run/desktop/password
unset VNC_PASSWORD VNC_PASSWORD_FILE
umask 022
exec /init "$@"
