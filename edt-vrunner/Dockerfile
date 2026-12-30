# check=skip=InvalidDefaultArgInFrom
# Нужен слой OneScript поверх EDT (см. scripts/build.sh edt).
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG VRUNNER_VERSION=3.2.0
RUN opm install "vanessa-runner@$VRUNNER_VERSION" && vrunner --version && 1cedtcli -version
ENV PATH=/opt/1C/1CE/edt:${PATH}
ENTRYPOINT ["/usr/bin/tini","--","vrunner"]
CMD ["--help"]
