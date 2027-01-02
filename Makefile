SHELL := /bin/bash
.DEFAULT_GOAL := help
.NOTPARALLEL:

export VERSION
components := server web client thin-client client-vnc client-xfce rac-gui sonar-scanner
.PHONY: help all check tools platform edt server32 executor elementscript runner crs jenkins-full $(components)
export SONAR_SCANNER_VERSION EDT_IMAGE

help:
	@echo 'make all VERSION=8.3.27.2342 | make jenkins-full VERSION=8.3.27.2342'
	@echo 'make tools | executor | elementscript | check'
	@echo 'make platform | server32 | runner | crs | $(components) VERSION=8.3.27.2342'
	@echo 'make edt VERSION=2026.1.3'

# crs использует тот же серверный образ. Make собирает его один раз.
all: VERSION := $(or $(VERSION),$(ONEC_VERSION),8.3.27.2490)
all: server client thin-client crs web

jenkins-full:
	@CHANGED=vrunner BUILD_JENKINS_FULL=true bash scripts/build.sh platform "$$VERSION"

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
