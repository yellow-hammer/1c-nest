SHELL := /bin/bash
.DEFAULT_GOAL := help
.NOTPARALLEL:

export VERSION
components := server web client thin-client client-vnc client-xfce rac-gui sonar-scanner
.PHONY: help check tools platform edt server32 executor elementscript runner crs $(components)

help:
	@echo 'make tools | executor | elementscript | check'
	@echo 'make platform | server32 | runner | crs | $(components) VERSION=8.3.27.2342'
	@echo 'make edt VERSION=2026.1.3'

check:
	@bash tests/plan.sh

tools:
	@bash scripts/build.sh tools

platform edt server32 executor elementscript:
	@bash scripts/build.sh "$@" "$$VERSION"

runner:
	@CHANGED=vrunner bash scripts/build.sh platform "$$VERSION"

crs: server
web: server
client-vnc sonar-scanner: client
client-xfce rac-gui: client-vnc
$(components):
	@bash scripts/build.sh component "$@" "$$VERSION"
