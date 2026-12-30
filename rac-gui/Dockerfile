ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/client-vnc:8.3.27
FROM ${BASE_IMAGE}
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends python3-tk \
 && rm -rf /var/lib/apt/lists/* && rac --version
COPY gui.py /opt/rac-gui.py
ENV HOME=/home/usr1cv8
USER 999:999
ENTRYPOINT ["/usr/bin/tini","--","1c-nest-display","python3","/opt/rac-gui.py"]
