#!/command/with-contenv sh
# shellcheck shell=sh
# В варианте с s6 сам агент всегда работает без прав root.
exec /command/s6-setuidgid jenkins /usr/local/bin/onec-agent swarm
