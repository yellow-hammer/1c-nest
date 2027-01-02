# PostgreSQL для 1С из репозитория Postgres Professional. Файлы дистрибутива
# остаются в промежуточной стадии. Версии и контрольные суммы в packages.sha256.
FROM ubuntu:22.04 AS packages
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl
WORKDIR /packages
COPY packages.sha256 .
RUN set -eu; while read -r hash file; do \
        curl -fSL --retry 4 --connect-timeout 20 -o "$file" \
          "https://repo.postgrespro.ru/1c/1c-17/ubuntu/pool/main/p/postgrespro-1c-17/$file"; \
    done < packages.sha256 && sha256sum -c packages.sha256

FROM ubuntu:22.04
ENV PATH=/opt/pgpro/1c-17/bin:${PATH} PGDATA=/var/lib/pgpro/data
RUN --mount=from=packages,source=/packages,target=/mnt/packages \
    apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        locales tzdata tini /mnt/packages/*.deb \
 && localedef -i ru_RU -f UTF-8 ru_RU.UTF-8 \
 && localedef -i en_US -f UTF-8 en_US.UTF-8 \
 && rm -rf /var/lib/apt/lists/* \
 && install -d -o postgres -g postgres -m 0700 /var/lib/pgpro /var/run/postgresql \
 && postgres --version
ENV LANG=ru_RU.UTF-8 PGHOST=/var/run/postgresql
COPY --chmod=755 entrypoint.sh /usr/local/bin/onec-postgres
USER postgres
EXPOSE 5432
STOPSIGNAL SIGINT
ENTRYPOINT ["/usr/bin/tini","--","onec-postgres"]
CMD ["postgres"]
