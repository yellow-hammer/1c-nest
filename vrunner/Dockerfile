# check=skip=InvalidDefaultArgInFrom
# vanessa-runner и Vanessa-ADD: слой поверх образа с клиентом 1С и OneScript (слой onescript).
#   docker build --build-arg BASE_IMAGE=<образ> -t vrunner:<тег> vrunner
# vanessa-runner 3 нужен OneScript 2, vanessa-runner 2 - OneScript 1.9:
#   docker build --build-arg BASE_IMAGE=<образ с OneScript 1.9> --build-arg VRUNNER_VERSION=2.6.2 -t <тег> vrunner
# ENTRYPOINT vrunner, дисплей клиенту 1С поднимается сам.

ARG BASE_IMAGE

FROM ${BASE_IMAGE}
ARG VRUNNER_VERSION=3.2.0
ARG ADD_VERSION=6.10.2
ARG ADD_SHA256=c0517a9f62134d4b20fd698b9af8dca14d46c42e2009f95c61e620df2c26348d
SHELL ["/bin/bash", "-eo", "pipefail", "-c"]
# Команда vrunner от opm заменяется своей: вызов через 1c-nest-display
RUN <<'EOF'
export OSCRIPTBIN=/usr/local/libexec/1c-nest
mkdir -p "$OSCRIPTBIN"
for attempt in 1 2 3; do
    timeout 600 opm install "vanessa-runner@$VRUNNER_VERSION" && break
    [ "$attempt" != 3 ] || exit 1
    sleep 15
done
# В хабе эта сборка помечена SNAPSHOT. Берём релиз с проверкой контрольной суммы.
curl --retry 3 -fsSL "https://github.com/vanessa-opensource/add/releases/download/v$ADD_VERSION/add-$ADD_VERSION.ospx" -o /tmp/add.ospx
echo "$ADD_SHA256  /tmp/add.ospx" | sha256sum -c -
opm install /tmp/add.ospx
rm /tmp/add.ospx
printf '#!/bin/sh\nexec %s %s/lib/vanessa-runner/src/main.os "$@"\n' \
	"$(command -v oscript)" "${ONESCRIPT_HOME:?Нужен образ со слоем onescript}" >"$OSCRIPTBIN/vrunner"
chmod 755 "$OSCRIPTBIN/vrunner"
EOF
COPY --chmod=0755 rootfs/usr/local/bin/ /usr/local/bin/
RUN case $VRUNNER_VERSION in 2.*) vrunner version ;; *) vrunner --version ;; esac
LABEL org.opencontainers.image.title="vanessa-runner ${VRUNNER_VERSION}"
ENTRYPOINT ["/usr/bin/tini", "--", "vrunner"]
