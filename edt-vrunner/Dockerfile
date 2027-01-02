# check=skip=InvalidDefaultArgInFrom
# Нужен слой OneScript поверх EDT (см. scripts/build.sh edt).
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG VRUNNER_VERSION=3.2.0
RUN <<'EOF'
set -eu
for attempt in 1 2 3; do
    timeout 600 opm install "vanessa-runner@$VRUNNER_VERSION" && break
    [ "$attempt" != 3 ] || exit 1
    sleep 15
done
vrunner --version
1cedtcli -version
EOF
ENV PATH=/opt/1C/1CE/edt:${PATH}
ENTRYPOINT ["/usr/bin/tini","--","vrunner"]
CMD ["--help"]
