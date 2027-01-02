#!/bin/bash
set -euo pipefail
chart=deploy/helm/1c-nest
helm=(docker run --rm -v "$PWD:/repo:ro" -w /repo alpine/helm:3.18.6@sha256:c6d8088ddb279625a2e1ca3b08b22c18c946d1f65c8b810f28f1597435a1134c)
schema=(docker run --rm -i ghcr.io/yannh/kubeconform:v0.7.0 -strict -summary)
"${helm[@]}" lint "$chart" --strict
"${helm[@]}" template test "$chart" | "${schema[@]}"
"${helm[@]}" template test "$chart" \
	--set postgres.enabled=true,postgres.existingSecret=pg,bootstrap.enabled=true \
	--set storage.enabled=true,desktop.enabled=true,desktop.admin=true,desktop.existingSecret=vnc \
	--set web.enabled=true,web.mode=dual,web.vrdSecret=web,web.apiVrdSecret=api,cluster.licenseSecret=licenses,test.runnerSuffix=-vrunner2-vnc |
	"${schema[@]}"
"${helm[@]}" template test "$chart" --set test.runnerSuffix=-vrunner2-vnc | grep -F 'vrunner init-dev --ibcmd'
for flag in postgres.enabled desktop.enabled bootstrap.enabled; do
	if "${helm[@]}" template test "$chart" --set "$flag=true" >/dev/null 2>&1; then
		echo "Отсутствуют обязательные параметры для $flag" >&2
		exit 1
	fi
done
