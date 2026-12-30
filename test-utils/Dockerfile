ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/vrunner:8.3.27-vnc
FROM ${BASE_IMAGE}
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    scrot xdotool imagemagick pandoc iputils-ping net-tools cifs-utils git git-lfs openssh-client \
 && rm -rf /var/lib/apt/lists/*
# Совместимость с командами снимков из автотестов.
COPY --chmod=755 nircmd /usr/local/bin/nircmd
ENTRYPOINT ["/usr/bin/tini","--","1c-nest-display"]
CMD ["xterm"]
