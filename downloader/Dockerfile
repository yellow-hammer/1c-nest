# Загрузчик дистрибутивов 1С с releases.1c.ru: yard и OneGet поверх образа onescript.
# Файлов 1С в образе нет.
#   docker build --build-arg BASE_IMAGE=<образ onescript> -t downloader downloader
#   docker run --rm -e ONEC_LOGIN -e ONEC_PASSWORD -v "$PWD/distr:/distr" downloader platform 8.3.27.2342 /distr
# Этим образом скачивают дистрибутив образы с платформой и EDT, см. стадию distr в их Dockerfile.

ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/onescript:2.2.1

# В релизе 0.6.3 старый вход на releases.1c.ru. Собираем вариант с поддержкой CAS.
FROM golang:1.26-alpine@sha256:4d2cf55d41880773be5cf6ad35fbdd53d3555d44e476a7892594482eac973bbe AS oneget
WORKDIR /src
ADD --checksum=sha256:6b2a94e94044fe0835f37b0ef02c7bda46fc84b9ace8c8ae816a33bebe73ee81 \
    https://codeload.github.com/Dumsik/oneget/tar.gz/59257524328aeaec219204b473633ea23989ff8d /tmp/oneget.tar.gz
RUN tar -xzf /tmp/oneget.tar.gz --strip-components=1 \
 && CGO_ENABLED=0 go build -mod=readonly -trimpath \
      -ldflags="-s -w -X main.version=0.6.3-cas -X main.commit=59257524328aeaec219204b473633ea23989ff8d" -o /oneget .

FROM ${BASE_IMAGE}
ARG YARD_VERSION=1.14.0
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends jq unzip \
 && rm -rf /var/lib/apt/lists/*
# Хаб пакетов иногда не отвечает
RUN for try in 1 2 3; do \
      timeout 600 opm install "yard@${YARD_VERSION}" && break; \
      [ "$try" = 3 ] && exit 1; \
      sleep 30; \
    done \
 && yard --version
COPY --from=oneget /oneget /usr/local/bin/oneget
RUN oneget --version
COPY --chmod=0755 onec-download /usr/local/bin/onec-download
LABEL org.opencontainers.image.title="yard ${YARD_VERSION}, OneGet 0.6.3-cas" \
      org.opencontainers.image.version="${YARD_VERSION}"
ENTRYPOINT ["onec-download"]
CMD ["help"]
