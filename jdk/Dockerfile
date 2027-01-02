# Полный JDK для сборочных агентов. Можно добавить к существующему образу Ubuntu.
ARG BASE_IMAGE=ubuntu:22.04
FROM ${BASE_IMAGE}
ARG OPENJDK_VERSION=17
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    ca-certificates locales "openjdk-${OPENJDK_VERSION}-jdk-headless" \
 && rm -rf /var/lib/apt/lists/* \
 && localedef -i ru_RU -c -f UTF-8 ru_RU.UTF-8 \
 && ln -s "/usr/lib/jvm/java-${OPENJDK_VERSION}-openjdk-$(dpkg --print-architecture)" /opt/jdk
ENV LANG=ru_RU.UTF-8 JAVA_HOME=/opt/jdk PATH=/opt/jdk/bin:${PATH}
RUN javac -version && java -version
WORKDIR /workspace
CMD ["jshell"]
