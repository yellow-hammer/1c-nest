#!/bin/bash
# Интеграционный тест на Linux. Использует только локальные образы и временный кластер kind.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ONEC_VERSION:?Точная версия платформы}" "${IMAGE_PREFIX:?Префикс образов}"
for cmd in kind helm kubectl; do command -v "$cmd" >/dev/null; done
tmp=$(mktemp -d)
export KUBECONFIG="$tmp/config"
name="nest-$(cat /proc/sys/kernel/random/uuid)"
cleanup() {
	if [[ $1 != 0 && -s $KUBECONFIG ]]; then
		kubectl get pods,svc,pvc || true
		kubectl get events --sort-by=.lastTimestamp | tail -40 || true
		for resource in job/demo-onec-init pod/demo-onec-test; do
			kubectl logs --tail=30 "$resource" || true
		done
	fi
	kind delete cluster --name "$name"
	rm -f "$KUBECONFIG" "$tmp/password"
	rmdir "$tmp"
}
trap 'cleanup $?' EXIT
kind create cluster --name "$name" --kubeconfig "$KUBECONFIG" --wait 120s
[[ $(kubectl config current-context) == "kind-$name" ]]
images=("$IMAGE_PREFIX/postgres:17.11")
for role in server web rac-gui vrunner; do
	images+=("$IMAGE_PREFIX/$role:$ONEC_VERSION")
done
kind load docker-image --name "$name" "${images[@]}"
umask 077
for secret in pg vnc; do
	head -c 24 /proc/sys/kernel/random/uuid >"$tmp/password"
	kubectl create secret generic "$secret" --from-file=password="$tmp/password"
	rm "$tmp/password"
done

release=(demo deploy/helm/1c-nest --wait --timeout 8m
	--set-string "registry=$IMAGE_PREFIX,platform=$ONEC_VERSION" --set pullPolicy=Never --set-json 'imagePullSecrets=[]'
	--set 'postgres.enabled=true,postgres.existingSecret=pg,bootstrap.enabled=true,storage.enabled=true'
	--set 'web.enabled=true,desktop.enabled=true,desktop.admin=true,desktop.existingSecret=vnc')
helm install "${release[@]}"
kubectl get pods,svc,pvc
helm test demo --logs --timeout 6m
kubectl delete pod demo-onec-test
sql=(kubectl exec demo-onec-postgres-0 -- psql -d demo -v ON_ERROR_STOP=1 -Atc)
tables=$("${sql[@]}" "select count(*) from pg_tables where schemaname='public'")
((tables > 0))
echo "В базе demo таблиц: $tables"
"${sql[@]}" 'create table keep_this as select 42 as value'
helm upgrade "${release[@]}"
"${sql[@]}" 'select value from keep_this' | grep -Fx 42
kubectl exec deploy/demo-onec-web -- curl -m 90 -fsS -o /dev/null -w 'HTTP /base/ %{http_code}\n' http://127.0.0.1:8080/base/
kubectl exec deploy/demo-onec-desktop -- curl -m 10 -fsS -o /dev/null -w 'noVNC %{http_code}\n' http://127.0.0.1:6080/
helm uninstall demo --wait
