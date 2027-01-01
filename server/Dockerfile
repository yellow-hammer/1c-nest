# Сервер 1С:Предприятия для Linux: агент кластера с сервером администрирования, сервер хранилища
# конфигураций и модули веб-сервера. В amd64 также входят ibcmd и ibsrv. Клиентов и конфигуратора нет.
# Дистрибутив скачивается при сборке, учётная запись releases.1c.ru передаётся секретами из переменных
# ONEC_LOGIN и ONEC_PASSWORD:
#   docker build --secret id=ONEC_LOGIN --secret id=ONEC_PASSWORD --build-arg ONEC_VERSION=<версия> \
#     -t server:<версия> server
# Каталог со скачанным дистрибутивом (setup-full-<версия>-x86_64.run) подставляется вместо скачивания:
#   docker build --build-context distr=<каталог> --build-arg ONEC_VERSION=<версия> -t server:<версия> server
# Команды контейнера описаны в 1c-nest-server.

ARG DOWNLOADER_IMAGE=ghcr.io/yellow-hammer/1c-nest/downloader:latest
ARG BASE_IMAGE=ubuntu:22.04

FROM --platform=$BUILDPLATFORM ${DOWNLOADER_IMAGE} AS distr
ARG DIST_KIND=platform
ARG ONEC_DOWNLOADER=yard
ARG ONEC_VERSION
ARG ONEC_PREVIEW=false
RUN --mount=type=secret,id=ONEC_LOGIN,env=ONEC_LOGIN,required=true \
    --mount=type=secret,id=ONEC_PASSWORD,env=ONEC_PASSWORD,required=true \
    onec-download "$DIST_KIND" "${ONEC_VERSION:?}" /distr

FROM ${BASE_IMAGE} AS install
ARG ONEC_VERSION
ARG ONEC_LANGUAGES=all
SHELL ["/bin/bash", "-eo", "pipefail", "-c"]
RUN --mount=type=bind,from=distr,target=/mnt/distr <<'EOF'
if [ "$(dpkg --print-architecture)" = i386 ]; then arch=i386; else arch=x86_64; fi
installer=$(find /mnt/distr -type f -name "setup-full-${ONEC_VERSION:?}-$arch.run" | head -1)
if [ -z "$installer" ]; then
	echo "В дистрибутиве нет setup-full-${ONEC_VERSION}-$arch.run" >&2
	exit 1
fi
install -m 0755 "$installer" /tmp/setup-full.run
# Состав зависит от версии. Английский встроен, ws — компонент веб-сервера.
available=$({ /tmp/setup-full.run --help 2>&1 || true; } | grep -E '(langs,|,langs|,ru,|,de,|,client_thin,|,server_admin,)' | tr ', ' '\n' | grep -Ex '[a-z]{2}(_[A-Z]{2})?' | grep -Ev '^(ws|en)$' | sort -u | paste -sd, -)
languages=$ONEC_LANGUAGES
if [[ $languages == all ]]; then languages=$available; fi
[[ $languages =~ ^[a-z]{2}(_[A-Z]{2})?(,[a-z]{2}(_[A-Z]{2})?)*$ ]] || exit 2
for lang in ${languages//,/ }; do
	[[ ,$available, == *",$lang,"* ]] || { echo "Язык $lang недоступен. Есть $available" >&2; exit 2; }
done
echo "Языки платформы: $languages"
# Клиент установщик ставит и без просьбы
/tmp/setup-full.run --mode unattended --enable-components "server,ws,config_storage_server,$languages" \
	--disable-components client_full
rm -f /tmp/setup-full.run
EOF
RUN <<'EOF'
if [ "$(dpkg --print-architecture)" = i386 ]; then arch=i386; else arch=x86_64; fi
dir=/opt/1cv8/$arch/${ONEC_VERSION}
for bin in ragent rmngr rphost ras rac ibcmd ibsrv crserver webinst; do
	[ -x "$dir/$bin" ] || { echo "Установщик не поставил $dir/$bin" >&2; exit 1; }
done
if [ -e "$dir/1cv8" ] || [ -e "$dir/1cv8c" ]; then
	echo 'Установщик поставил клиент' >&2
	exit 1
fi
# Файловый режим 32-битного автономного сервера зависает при открытии 1CD.
# В Compose для него предусмотрен отдельный сервис той же версии на amd64.
if [ "$arch" = i386 ]; then rm -f "$dir/ibcmd" "$dir/ibsrv"; fi
rm -rf "$dir/ExtDst" "$dir/docs" "$dir"/readme*
# Своя libstdc++ платформы старше системной
rm -f "$dir"/libstdc++.so.6*
ln -sfn "$dir" /opt/1cv8/current
EOF

FROM ${BASE_IMAGE} AS server
ARG ONEC_VERSION
SHELL ["/bin/bash", "-eo", "pipefail", "-c"]
RUN <<'EOF'
# Без /etc/services из netbase ibcmd 8.3.20 падает при определении имени компьютера.
packages=(ca-certificates curl locales tzdata procps iproute2 netbase tini
	fontconfig fonts-dejavu-core libgsf-1-114 libodbc1 liblcms2-2)
# ibsrv 8.5 запускает службу полнотекстового поиска на Java.
if dpkg --compare-versions "$ONEC_VERSION" ge 8.5; then
	packages+=(openjdk-17-jre-headless)
fi
# С 8.5.4 audio.so и lobridge64.so загружают системные OpenAL и UNO.
if dpkg --compare-versions "$ONEC_VERSION" ge 8.5.4; then
	packages+=(libopenal1 libuno-cppuhelpergcc3-3 libuno-purpenvhelpergcc3-3)
fi
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "${packages[@]}"
if dpkg --compare-versions "$ONEC_VERSION" ge 8.5.4; then
	# Зависимости libuno_cppuhelpergcc3 лежат вне стандартных путей загрузчика.
	echo /usr/lib/libreoffice/program > /etc/ld.so.conf.d/1c-uno.conf
	ldconfig
fi
rm -rf /var/lib/apt/lists/*
localedef -i ru_RU -c -f UTF-8 -A /usr/share/locale/locale.alias ru_RU.UTF-8
EOF
RUN groupadd -r -g 999 grp1cv8 \
 && useradd -r -u 999 -g grp1cv8 -m -d /home/usr1cv8 -s /bin/bash usr1cv8 \
 && install -d -o usr1cv8 -g grp1cv8 /home/usr1cv8/.1cv8 /var/1C/licenses
COPY --chmod=0755 rootfs/usr/local/bin/ /usr/local/bin/
COPY --from=install /opt/1cv8 /opt/1cv8
# Системных библиотек должно хватать всем программам и модулям сервера
RUN <<'EOF'
cd /opt/1cv8/current
if [ ! -e jre ] && dpkg --compare-versions "$ONEC_VERSION" ge 8.5; then
	java=$(readlink -f /usr/bin/java)
	ln -s "${java%/bin/java}" jre
	./jre/bin/java -version
fi
missing=$(find . -maxdepth 1 -type f \( -name '*.so*' -o -perm -u+x \) -print0 |
	LD_LIBRARY_PATH=$PWD xargs -0 -n1 sh -c 'ldd "$0" 2>/dev/null | sed -n "s|.* => not found|$0: &|p"')
if [ -n "$missing" ]; then
	echo "$missing" >&2
	exit 1
fi
if [ -x ./ibcmd ]; then ./ibcmd --version; fi
EOF
ENV LANG=ru_RU.UTF-8 \
    LC_ALL=ru_RU.UTF-8 \
    PATH=/opt/1cv8/current:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    ONEC_VERSION=${ONEC_VERSION}
LABEL org.opencontainers.image.title="1C:Enterprise server ${ONEC_VERSION}" \
      org.opencontainers.image.version="${ONEC_VERSION}"
EXPOSE 1540 1541 1542 1545 1560-1591
ENTRYPOINT ["/usr/bin/tini", "-g", "--", "1c-nest-server"]
CMD ["ragent"]
