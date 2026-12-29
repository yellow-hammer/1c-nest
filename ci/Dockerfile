# Слой для CI с git, gitsync, yard и средствами разбора отчётов.
ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/downloader:latest
FROM ${BASE_IMAGE}
ARG GITSYNC_VERSION=3.9.2
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git openssh-client python3 \
 && rm -rf /var/lib/apt/lists/* \
 && opm install "gitsync@${GITSYNC_VERSION}" \
 && gitsync --version && yard --version
WORKDIR /workspace
LABEL org.opencontainers.image.title="OneScript CI, yard, gitsync"
ENTRYPOINT []
CMD ["bash"]
