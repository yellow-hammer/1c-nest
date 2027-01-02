ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/client-vnc:8.3.27
FROM ${BASE_IMAGE}
USER root
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends python3-tk \
 && rm -rf /var/lib/apt/lists/* && rac --version
COPY gui.py /opt/rac-gui.py
ENV HOME=/home/usr1cv8
USER 999:999
COPY --chmod=755 start.sh /usr/local/bin/rac-gui
ENTRYPOINT ["/usr/bin/tini","--","rac-gui"]
