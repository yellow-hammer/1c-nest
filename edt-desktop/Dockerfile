# Этап vnc на базе EDT. Скрипт дисплея берём из контекста display (client/rootfs).
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG EDITING_REF=df53c91deb5ad339cf314767aeaaf481e5590840
ENV EDT_HOME=/opt/1C/1CE/edt
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    xvfb xauth xdg-utils curl unzip dbus-x11 libwebkit2gtk-4.0-37 fonts-dejavu-core procps iproute2 x11-utils \
 && rm -rf /var/lib/apt/lists/* && useradd --create-home --uid 10001 edt && chown edt /workspace
COPY --from=display --chmod=755 /usr/local/bin/1c-nest-display /usr/local/bin/
RUN <<'EOF'
set -eu
case "$EDT_VERSION" in
    2023.*) version=0.5.0; sha=2a3bba9bf3ba69d302bdfa049249d09eaf5b42c5497739b77be1bb7bc7011630 ;;
    2026.1.*) version=0.6.1; sha=737c715629ac51f4b1eb4a81efa84db5cb009646e62f867337a0f2445c7951aa ;;
    *) version=0.6.0; sha=d398738d25ef5c60e817766a8d909734c046328d6e689e3a1843de10bdd7e57d ;;
esac
curl -fsSL --retry 4 "https://raw.githubusercontent.com/Pravets/edt-editing/$EDITING_REF/$version/repo.zip" -o /tmp/editing.zip
echo "$sha  /tmp/editing.zip" | sha256sum -c -
unzip -q /tmp/editing.zip -d /tmp/editing
cd "$EDT_HOME"
xvfb-run -a ./1cedt -nosplash -clean -application org.eclipse.equinox.p2.director \
    -repository file:///tmp/editing -installIU org.mard.dt.editing.feature.feature.group
grep -F "org.mard.dt.editing.ui,$version." configuration/org.eclipse.equinox.simpleconfigurator/bundles.info
# После установки плагина OSGi не должен читать кэш старого набора модулей.
rm -rf configuration/org.eclipse.osgi configuration/org.eclipse.core.runtime
chown -R edt configuration
rm -rf /tmp/editing /tmp/editing.zip
EOF
USER edt
ENV HOME=/home/edt NO_AT_BRIDGE=1
ENTRYPOINT ["/usr/bin/tini","-g","--","1c-nest-display","/opt/1C/1CE/edt/1cedt"]
CMD ["-nosplash","-data","/workspace"]
