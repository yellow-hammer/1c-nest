#!/bin/sh
set -eu
case ${ONEC_VNC_APP:-1cv8} in
	1cv8) exec 1cv8 "$@" ;;
	1cv8c) exec 1cv8c "$@" ;;
	xterm) exec xterm -fa 'DejaVu Sans Mono' -fs 13 -geometry 100x32 "$@" ;;
	*) echo "ONEC_VNC_APP: выберите 1cv8, 1cv8c или xterm" >&2; exit 2 ;;
esac
