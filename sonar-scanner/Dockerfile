# Для анализа BSL нужны справочные файлы конкретной версии платформы.
ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/platform:8.3.27
ARG SONAR_SCANNER_VERSION=12.1.0.3233_8.0.1@sha256:23ca0f137965d9dff2198074043fd48d386280bc5d0ccac8c8349cea4cf096a9
FROM eclipse-temurin:25-jdk-jammy@sha256:511b1bc3d37a73f53a66a5bb38f15ec4564214eb4db3ecc3dad364352e7429e5 AS jdk
WORKDIR /workspace
CMD ["jshell"]

FROM ${BASE_IMAGE} AS platform
ARG ONEC_VERSION
RUN test "$ONEC_VERSION" = "$(basename "$(readlink -f /opt/1cv8/current)")" \
 && mkdir /help && cd /opt/1cv8/current && cp shcntx_root.hbk shcntx_ru.hbk shlang_root.hbk shlang_ru.hbk /help/

FROM sonarsource/sonar-scanner-cli:${SONAR_SCANNER_VERSION}
ARG ONEC_VERSION
COPY --from=jdk /opt/java/openjdk /opt/jdk
ENV JAVA_HOME=/opt/jdk PATH=/opt/jdk/bin:${PATH} SONAR_SCANNER_SKIP_JRE_PROVISIONING=true
RUN javac -version && sonar-scanner --version
ENV ONEC_VERSION=${ONEC_VERSION} ONEC_HELP=/opt/1cv8/x86_64/${ONEC_VERSION}
COPY --from=platform /help/ /opt/1cv8/x86_64/${ONEC_VERSION}/
