# Альтернатива загрузке: --build-context archive=./distr с файлом executor.zip.
FROM ubuntu:24.04 AS archive
ARG PRODUCT=executor
ARG VERSION=3.0.2.2
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl
RUN --mount=type=secret,id=DEV1C_EXECUTOR_API_KEY,required=true <<'EOF'
set -eu
case "$PRODUCT" in executor|elementscript) ;; *) exit 2 ;; esac
case "$VERSION" in ''|*[!0-9.]*) exit 2 ;; esac
# Заголовок с ключом не передаётся при перенаправлении на CDN.
umask 077
header=$(mktemp)
trap 'rm -f "$header"' EXIT
printf 'X-Developer-1c-Api: %s\n' "$(cat /run/secrets/DEV1C_EXECUTOR_API_KEY)" >"$header"
location=$(curl --fail --silent --show-error --retry 3 --max-time 600 \
    --header "@$header" -o /executor.zip -w '%{redirect_url}' \
    "https://developer.1c.ru/applications/Console/api/v1/download/$PRODUCT/$VERSION/linux")
if [ -n "$location" ]; then
    curl -fsSL --retry 3 --proto '=https' --max-time 600 -o /executor.zip "$location"
fi
EOF

FROM ubuntu:24.04 AS install
RUN apt-get update && apt-get install -y --no-install-recommends unzip
RUN --mount=from=archive,source=/executor.zip,target=/tmp/installer.zip <<'EOF'
set -eu
unzip -q /tmp/installer.zip -d /tmp/product
bin=$(find /tmp/product -type f \( -name executor -o -name script -o -name elementscript \) | head -1)
test -n "$bin"
mkdir /opt/product
cp -a "$(dirname "$bin")/." /opt/product/
chmod +x "/opt/product/$(basename "$bin")"
ln -s "$(basename "$bin")" /opt/product/launch
EOF

FROM ubuntu:24.04
RUN apt-get update && apt-get install -y --no-install-recommends locales ca-certificates libstdc++6 zlib1g libfontconfig1 tini \
 && rm -rf /var/lib/apt/lists/* && localedef -i ru_RU -f UTF-8 ru_RU.UTF-8
ENV LANG=ru_RU.UTF-8 PATH=/opt/product:${PATH}
COPY --from=install /opt/product /opt/product
WORKDIR /workspace
ENTRYPOINT ["/usr/bin/tini","--","/opt/product/launch"]
CMD ["--help"]
