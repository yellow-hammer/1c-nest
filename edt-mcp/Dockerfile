# Две независимые установки EDT. Плагины используют один и тот же HTTP-порт.
ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/edt:2026.1
FROM ${BASE_IMAGE}
ARG PLUGIN=ditrix
ENV EDT_HOME=/opt/1C/1CE/edt MCP_PLUGIN=${PLUGIN}
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    xvfb xauth xdg-utils curl unzip dbus-x11 python3 socat libwebkit2gtk-4.0-37 \
 && rm -rf /var/lib/apt/lists/* && useradd --create-home --uid 10001 edt \
 && install -d -o edt -g edt -m 700 /run/mcp && chown edt /workspace
RUN --mount=type=bind,source=plugins.lock,target=/tmp/plugins.lock <<'EOF'
set -eu
key=$MCP_PLUGIN
case "$key:$EDT_VERSION" in ditrix:2025.2.*) key=ditrix-2025 ;; esac
read -r name version sha url feature <<LOCK
$(grep "^$key " /tmp/plugins.lock)
LOCK
test "$name" = "$key"
# У этих версий проверена привязка HTTP к loopback. Старый DitriX требует --network none.
case "$key:$version" in
    ditrix:2.18.1|codepilot:0.1.7.20260621-1006) echo "$key" >/etc/onec-mcp-loopback ;;
esac
case "$url" in */v"$version"/*) ;; *) exit 1 ;; esac
curl -fsSL --retry 4 -o /tmp/update.zip "$url"
echo "$sha  /tmp/update.zip" | sha256sum -c -
unzip -q /tmp/update.zip -d /tmp/update
cd "$EDT_HOME"
xvfb-run -a ./1cedt -nosplash -clean -application org.eclipse.equinox.p2.director \
    -repository file:///tmp/update -installIU "$feature"
info=configuration/org.eclipse.equinox.simpleconfigurator/bundles.info
if [ "$MCP_PLUGIN" = codepilot ]; then
    grep '^com.codepilot1c.core,' "$info"
    sed -i '/^com\.codepilot1c\.core,/s/,false$/,true/' "$info"
    cat >>1cedt.ini <<INI

-Dcodepilot.mcp.enabled=true
-Dcodepilot.mcp.host.http.enabled=true
-Dcodepilot.mcp.host.http.bindAddress=127.0.0.1
-Dcodepilot.mcp.host.http.port=8765
-Dcodepilot.mcp.host.policy.defaultMutationDecision=DENY
-Dcodepilot.mcp.host.policy.exposedTools=*
-Declipse.ignoreApp=true
-Dosgi.noShutdown=true
INI
else
    grep '^com.ditrix.edt.mcp.server,' "$info"
fi
rm -rf /tmp/update /tmp/update.zip
chmod -R u+rwX configuration
chown -R edt configuration
EOF
COPY --chmod=755 start.sh bridge.py /usr/local/bin/
USER edt
ENV HOME=/home/edt NO_AT_BRIDGE=1
ENTRYPOINT ["/usr/bin/tini","-g","--","/usr/local/bin/start.sh"]
