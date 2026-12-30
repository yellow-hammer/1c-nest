ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/server:8.3.27
FROM ${BASE_IMAGE}
RUN test -s /opt/1cv8/current/wsap24.so \
 && apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends apache2-bin \
 && rm -rf /var/lib/apt/lists/* \
 && install -d -o usr1cv8 -g grp1cv8 /run/onec-http /srv/onec
COPY httpd.conf /etc/onec-httpd.conf
COPY --chmod=755 start.sh /usr/local/bin/onec-http
ENV HOME=/home/usr1cv8
USER 999:999
EXPOSE 8080
ENTRYPOINT ["/usr/bin/tini","-g","--","onec-http"]
