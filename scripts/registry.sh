#!/bin/bash
# Хост и пространство имён задаются администратором, а не инициатором сборки.
check_registry() {
	case ${DOCKERHUB_MODE:-off} in
	off) ;;
	public | all)
		if ! [[ ${DOCKERHUB_NAMESPACE:-} =~ ^[a-z0-9][a-z0-9_-]*$ && $DOCKERHUB_NAMESPACE != library ]]; then
			echo 'Укажите DOCKERHUB_NAMESPACE без адреса реестра и слешей' >&2
			return 1
		fi ;;
	*) echo 'DOCKERHUB_MODE должен быть off, public или all' >&2; return 1 ;;
	esac
	[[ ${EXTERNAL:-false} == true ]] || return 0
	if [[ $1 != workflow_dispatch || $2 != refs/heads/main || ${PUBLISH:-} != true || ${NEW_ONLY:-} == true ]]; then
		echo 'Для внешнего реестра нужен ручной запуск из main с publish=true и new_only=false' >&2
		return 1
	fi
	local host='[a-z0-9][a-z0-9.-]*(:[0-9]{1,5})?' path='[a-z0-9]+([._-][a-z0-9]+)*'
	if ! [[ ${NEST_REGISTRY:-} =~ ^$host(/$path)+$ && ${NEST_REGISTRY%%/*} == *[.:]* ]] || [[ $NEST_REGISTRY == *..* ]]; then
		echo 'Укажите NEST_REGISTRY в формате registry.example.org[:порт]/организация/проект' >&2
		return 1
	fi
}

# После записи маркера проверяем доступ тем же клиентом с пустой конфигурацией.
# Один 401 на /v2/ недостаточен: реестр может выдать анонимный Bearer-токен.
verify_private() (
	local ref=$1 config err
	docker pull -q "$ref" >/dev/null || exit 1
	config=$(mktemp -d)
	trap 'rm -rf "$config"' EXIT
	if err=$(docker --config "$config" pull -q "$ref" 2>&1); then
		echo "::error::Доступен анонимный pull $ref" >&2
		exit 1
	fi
	if ! grep -qiE 'unauthorized|authentication required|access denied|denied:|insufficient.scope|no basic auth credentials|40[13] (Forbidden|Unauthorized)' <<<"$err"; then
		echo "::error::Не удалось подтвердить ограничение чтения $ref" >&2
		exit 1
	fi
)
