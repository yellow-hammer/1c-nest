# Слой для CI с git, gitsync, yard и средствами разбора отчётов.
ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/downloader:latest
FROM ${BASE_IMAGE} AS tools
ARG GITSYNC_VERSION=3.9.2
ARG GITSYNC_SHA256=7223302951502520ed9f1293ea1dba916509467bf294b49934283351af5448af
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git openssh-client \
 && rm -rf /var/lib/apt/lists/* \
 && curl --retry 4 -fsSL "https://github.com/oscript-library/gitsync/releases/download/v$GITSYNC_VERSION/gitsync-$GITSYNC_VERSION.ospx" -o /tmp/gitsync.ospx \
 && echo "$GITSYNC_SHA256  /tmp/gitsync.ospx" | sha256sum -c - \
 && opm install /tmp/gitsync.ospx \
 && rm /tmp/gitsync.ospx \
 && gitsync --version
WORKDIR /workspace

FROM tools AS gitsync
LABEL org.opencontainers.image.title="gitsync"
COPY --chmod=755 run-gitsync /usr/local/bin/
ENTRYPOINT ["/usr/local/bin/run-gitsync"]
CMD ["--help"]

FROM tools AS ci
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends python3 \
 && rm -rf /var/lib/apt/lists/* && yard --version
LABEL org.opencontainers.image.title="OneScript CI, yard, gitsync"
ENTRYPOINT []
CMD ["bash"]
