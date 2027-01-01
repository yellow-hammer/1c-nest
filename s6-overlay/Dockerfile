# s6-overlay v3 для своих служб или готового рабочего стола с клиентом 1С.
ARG BASE_IMAGE=ubuntu:22.04
FROM ubuntu:22.04 AS dist
ARG S6_VERSION=3.2.3.2
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends curl ca-certificates xz-utils
RUN <<'EOF'
set -eu
mkdir /overlay
for arch in noarch x86_64; do
    curl -fsSL --retry 4 "https://github.com/just-containers/s6-overlay/releases/download/v$S6_VERSION/s6-overlay-$arch.tar.xz" -o "$arch.tar.xz"
done
sha256sum -c <<SUM
5379750ed30a84bbd2e2dd74847ba6b5bd29cd0b2e3ea2ec58049b57eb2eda12  noarch.tar.xz
e6befcc96a437a3831386ecfc51808c5d3e939dc5fe3c02ae9284599e8aa2408  x86_64.tar.xz
SUM
for arch in noarch x86_64; do tar -C /overlay -Jxpf "$arch.tar.xz"; done
EOF

FROM ${BASE_IMAGE} AS supervised
COPY --from=dist /overlay/ /
ENTRYPOINT ["/init"]

FROM supervised AS desktop
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    xfce4 xfce4-goodies xfce4-terminal dbus-x11 x11-utils \
 && rm -rf /var/lib/apt/lists/*
COPY *.desktop /usr/share/applications/
RUN printf '[Desktop Entry]\nType=Application\nName=1C\nExec=/usr/local/bin/1c-nest-session\nOnlyShowIn=XFCE;\n' >/etc/xdg/autostart/onec.desktop
COPY --chmod=755 desktop.sh service.sh /usr/local/lib/1c-nest/
RUN for name in xvfb xfce x11vnc websockify; do \
    mkdir -p "/etc/services.d/$name" && \
    printf '#!/command/with-contenv sh\nexec /command/s6-setuidgid usr1cv8 /usr/local/lib/1c-nest/service.sh %s\n' "$name" >"/etc/services.d/$name/run" && \
    chmod 755 "/etc/services.d/$name/run" || exit 1; done
ENV DISPLAY=:0
ENTRYPOINT ["/usr/local/lib/1c-nest/desktop.sh"]
HEALTHCHECK --interval=10s --start-period=30s --timeout=5s \
    CMD curl -fsS -o /dev/null http://127.0.0.1:6080/vnc.html && pgrep -u usr1cv8 -x xfwm4 && pgrep -u usr1cv8 -x x11vnc

FROM supervised AS swarm
USER root
COPY --chmod=755 swarm.sh /etc/services.d/swarm/run

FROM supervised AS base
