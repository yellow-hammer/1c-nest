ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/vrunner:8.3.27-vnc
FROM ${BASE_IMAGE} AS tools
ARG PACKMAN_VERSION=0.8.0
ARG DEPLOYKA_VERSION=0.7.1
ARG VA_VERSION=1.2.43.55
RUN <<'EOF'
set -eu
for package in "packman@$PACKMAN_VERSION" "deployka@$DEPLOYKA_VERSION" "vanessa-automation@$VA_VERSION"; do
    for attempt in 1 2 3; do
        timeout 600 opm install "$package" && break
        [ "$attempt" != 3 ] || exit 1
        sleep 15
    done
done
if [ ! -x /usr/local/bin/1c-nest-display ]; then
    ln -sf /usr/local/libexec/1c-nest/vrunner "$OSCRIPTBIN/vrunner"
fi
command -v packman
command -v deployka
test -s "$ONESCRIPT_HOME/lib/vanessa-automation/vanessa-automation.epf"
vrunner --version
EOF
ENV VANESSA_AUTOMATION=/opt/onescript/lib/vanessa-automation/vanessa-automation.epf
ENTRYPOINT []
CMD ["bash"]

FROM tools AS desktop
ARG TEST_UTILS_EXTRA_PACKAGES=
RUN <<'EOF'
set -eu
set -f
for package in $TEST_UTILS_EXTRA_PACKAGES; do
    case "$package" in [!a-z0-9]*|*[!a-z0-9+.-]*|*-) echo "Ошибка в названии пакета: $package" >&2; exit 2 ;; esac
done
apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    scrot xdotool imagemagick pandoc iputils-ping net-tools cifs-utils git git-lfs openssh-client $TEST_UTILS_EXTRA_PACKAGES \
 && rm -rf /var/lib/apt/lists/*
EOF
# Совместимость с командами снимков из автотестов.
COPY --chmod=755 nircmd /usr/local/bin/nircmd
ENTRYPOINT ["/usr/bin/tini","--","1c-nest-display"]
CMD ["xterm"]
