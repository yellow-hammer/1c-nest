#!/bin/sh
set -eu
export HOME=/home/usr1cv8 USER=usr1cv8 LOGNAME=usr1cv8 XDG_RUNTIME_DIR=/run/desktop
case "$1" in
	xvfb) exec Xvfb "$DISPLAY" -screen 0 "${ONEC_NEST_SCREEN:-1440x900x24}" -nolisten tcp -noreset ;;
	websockify) exec websockify --web /usr/share/novnc 6080 127.0.0.1:5900 ;;
esac
until xdpyinfo >/dev/null 2>&1; do sleep 0.3; done
case "$1" in
	xfce)
		cd "$HOME"
		exec dbus-run-session -- xfce4-session ;;
	x11vnc)
		exec x11vnc -display "$DISPLAY" -rfbport 5900 -rfbauth /run/desktop/password \
			-noipv6 -forever -shared -quiet ;;
	*) exit 2 ;;
esac
