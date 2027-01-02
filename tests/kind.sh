#!/bin/bash
# Интеграционный тест на Linux. Использует только локальные образы и временный кластер kind.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${IMAGE_PREFIX:?Префикс образов}"
group=${1:-chart}
case "$group" in
	platform|chart) : "${ONEC_VERSION:?Точная версия платформы}" ;;
	tools|edt) ;;
	*) exit 2 ;;
esac
for cmd in kind helm kubectl; do command -v "$cmd" >/dev/null; done
tmp=$(mktemp -d)
export KUBECONFIG="$tmp/config"
name="nest-$(cat /proc/sys/kernel/random/uuid)"
forward=
resource=
cleanup() {
	if [[ -n $forward ]]; then kill "$forward" 2>/dev/null || true; fi
	if [[ $1 != 0 && -s $KUBECONFIG ]]; then
		kubectl get pods,svc,pvc || true
		kubectl get events --sort-by=.lastTimestamp | tail -40 || true
		if [[ -n $resource ]]; then
			kubectl logs --tail=30 --all-containers "$resource" || true
		elif [[ $group == chart || $group == platform ]]; then
			kubectl logs --tail=30 job/demo-onec-init || true
			kubectl logs --tail=30 pod/demo-onec-test || true
		fi
	fi
	kind delete cluster --name "$name"
	rm -f "$KUBECONFIG" "$tmp"/{pg,vnc,mcp,selected,manifest}
	rmdir "$tmp"
}
trap 'cleanup $?' EXIT
kind create cluster --name "$name" --kubeconfig "$KUBECONFIG" --wait 120s
[[ $(kubectl config current-context) == "kind-$name" ]]
images=()
if [[ $group == chart ]]; then
	for role in server web rac-gui vrunner; do
		images+=("$IMAGE_PREFIX/$role:$ONEC_VERSION")
	done
else
	python3 -B tests/catalog.py select <"${2:?Список образов}" >"$tmp/selected"
	[[ -s $tmp/selected ]]
	if [[ $group == platform ]] && grep -Fxq "$IMAGE_PREFIX/jenkins:$ONEC_VERSION-full" "$2"; then
		echo "jenkins $ONEC_VERSION-full job -" >>"$tmp/selected"
	fi
	while read -r role tag _; do images+=("$IMAGE_PREFIX/$role:$tag"); done <"$tmp/selected"
fi
case "$group" in
	chart|platform) images+=("$IMAGE_PREFIX/postgres:17.11") ;;
	edt) images+=("$IMAGE_PREFIX/mcp-http:1") ;;
esac
kind load docker-image --name "$name" "${images[@]}"
umask 077
for secret in pg vnc mcp; do
	head -c 24 /proc/sys/kernel/random/uuid >"$tmp/$secret"
	kubectl create secret generic "$secret" --from-file=password="$tmp/$secret"
done

if [[ $group != chart ]]; then
	while read -r role tag type secret; do
		echo "Проверка $role:$tag"
		opts=(--local --tag "$tag")
		if [[ $secret != - ]]; then opts+=(--secret "$secret"); fi
		python3 -B scripts/nest.py kube "${opts[@]}" "$role" >"$tmp/manifest"
		resource="$type/$role"
		kubectl create -f "$tmp/manifest"
		if [[ $type == job ]]; then
			kubectl wait --for=condition=complete --timeout=180s "$resource"
			kubectl logs "$resource" --tail=5
		else
			kubectl wait --for=condition=Ready --timeout=480s "$resource"
		fi
		if [[ $secret == mcp ]]; then
			# Другой Pod не должен иметь доступа к HTTP плагина в обход прокси.
			ip=$(kubectl get "$resource" -o jsonpath='{.status.podIP}')
			probe=(kubectl exec "$resource" -c "$role" -- curl --noproxy '*' -s -m 5 -o /dev/null)
			"${probe[@]}" http://127.0.0.1:8765/health
			if "${probe[@]}" "http://$ip:8765/health"; then exit 1; fi
			kubectl port-forward "$resource" 18766:8766 --address 127.0.0.1 &
			forward=$!
			python3 -B tests/mcp-http.py 18766 "$tmp/mcp"
			kill "$forward"
			wait "$forward" || true
			forward=
			echo "Kubernetes: mcp-http:1 OK ($role)"
		fi
		kubectl delete "$resource" --wait --timeout=120s --grace-period=5
		resource=
		echo "Kubernetes: $role:$tag OK"
	done <"$tmp/selected"
fi
[[ $group == chart || $group == platform ]] || exit 0

release=(demo deploy/helm/1c-nest --wait --timeout 8m
	--set-string "registry=$IMAGE_PREFIX,platform=$ONEC_VERSION" --set pullPolicy=Never --set-json 'imagePullSecrets=[]'
	--set 'postgres.enabled=true,postgres.existingSecret=pg,bootstrap.enabled=true,storage.enabled=true'
	--set 'web.enabled=true,web.mode=dual,desktop.enabled=true,desktop.admin=true,desktop.existingSecret=vnc')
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
for path in client api; do
	kubectl exec deploy/demo-onec-web -- curl -m 90 -fsS -o /dev/null -w "HTTP /$path/ %{http_code}\n" "http://127.0.0.1:8080/$path/"
done
kubectl exec deploy/demo-onec-desktop -- curl -m 10 -fsS -o /dev/null -w 'noVNC %{http_code}\n' http://127.0.0.1:6080/
helm uninstall demo --wait
