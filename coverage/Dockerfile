ARG EDT_IMAGE=ghcr.io/yellow-hammer/1c-nest/edt:2026.1
ARG BASE_IMAGE=eclipse-temurin:21-jre-jammy
FROM ${EDT_IMAGE} AS edt
FROM ubuntu:22.04 AS install
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates
ARG COVERAGE_VERSION=2.8.0
ARG COVERAGE_SHA=c9220b9681363199257646a4b67833179b7bc9abdad6505b58d94c228ee14150
RUN curl --retry 4 -fsSL "https://github.com/1c-syntax/Coverage41C/releases/download/v$COVERAGE_VERSION/Coverage41C-$COVERAGE_VERSION.tar" -o /tmp/coverage.tar \
 && echo "$COVERAGE_SHA  /tmp/coverage.tar" | sha256sum -c - \
 && mkdir /opt/coverage && tar -xf /tmp/coverage.tar --strip-components=1 -C /opt/coverage
# Нужны только отладочные библиотеки из поставки EDT.
RUN --mount=from=edt,source=/opt/1C,target=/mnt/edt \
    mkdir /opt/debug && for name in core model; do \
        jar=$(find /mnt/edt -name "com._1c.g5.v8.dt.debug.${name}_*.jar" -print -quit); \
        test -n "$jar" && cp -L "$jar" /opt/debug/ || exit 1; \
    done
FROM ${BASE_IMAGE}
COPY --from=install /opt/coverage /opt/coverage
COPY --from=install /opt/debug /opt/debug
ENV EDT_LOCATION=/opt/debug PATH=/opt/coverage/bin:${PATH}
RUN chmod +x /opt/coverage/bin/Coverage41C
WORKDIR /workspace
ENTRYPOINT ["Coverage41C"]
CMD ["--help"]
