# Загрузчик дистрибутивов 1С с releases.1c.ru: yard и OneGet поверх образа onescript.
# Файлов 1С в образе нет.
#   docker build --build-arg BASE_IMAGE=<образ onescript> -t downloader downloader
#   docker run --rm -e ONEC_LOGIN -e ONEC_PASSWORD -v "$PWD/distr:/distr" downloader platform 8.3.27.2342 /distr
# Этим образом скачивают дистрибутив образы с платформой и EDT, см. стадию distr в их Dockerfile.

ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/onescript:2.2.1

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
ARG ONEGET_VERSION=0.6.3
RUN curl --retry 4 -fsSL "https://github.com/firstBitMarksistskaya/oneget/releases/download/$ONEGET_VERSION/oneget_Linux_x86_64.tar.gz" -o /tmp/oneget.tar.gz \
 && echo '38e784c2bca05660040b5a0cc6e60fddc55ae6fa6eadc8f841af08eeb2755700  /tmp/oneget.tar.gz' | sha256sum -c - \
 && tar -xzf /tmp/oneget.tar.gz -C /usr/local/bin oneget \
 && rm /tmp/oneget.tar.gz \
 && oneget --version
COPY --chmod=0755 onec-download /usr/local/bin/onec-download
LABEL org.opencontainers.image.title="yard ${YARD_VERSION}, OneGet ${ONEGET_VERSION}" \
      org.opencontainers.image.version="${YARD_VERSION}"
ENTRYPOINT ["onec-download"]
CMD ["help"]
