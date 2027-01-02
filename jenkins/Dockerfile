# Агенты Jenkins для Kubernetes и Swarm поверх ci, edt-vrunner или vrunner.
ARG BASE_IMAGE=ghcr.io/yellow-hammer/1c-nest/ci:2.2.1
ARG COVERAGE_IMAGE=ghcr.io/yellow-hammer/1c-nest/coverage:2026.1
FROM ${COVERAGE_IMAGE} AS coverage
FROM ${BASE_IMAGE} AS agent
USER root
ARG REMOTING=3403.v9b_0a_97a_ee535
ARG SWARM=1258.vda_14ddda_0613
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates curl git git-lfs openssh-client tini openjdk-21-jre-headless \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --uid 10001 --shell /bin/bash jenkins \
 && install -d -o jenkins -g jenkins /home/jenkins/agent \
 && mkdir -p /opt/jenkins \
 && curl --retry 4 -fsSL "https://repo.jenkins-ci.org/releases/org/jenkins-ci/main/remoting/$REMOTING/remoting-$REMOTING.jar" -o /opt/jenkins/agent.jar \
 && echo 'e637f642b34825c26c5df077f8323fab0944ea3056fab88ff30bd7bffe5609c6  /opt/jenkins/agent.jar' | sha256sum -c - \
 && curl --retry 4 -fsSL "https://repo.jenkins-ci.org/releases/org/jenkins-ci/plugins/swarm-client/$SWARM/swarm-client-$SWARM.jar" -o /opt/jenkins/swarm.jar \
 && echo 'e7cf178ec091e7c6c65aa669ed981bb28bf712eb36cdb2db5e4c90118c26e534  /opt/jenkins/swarm.jar' | sha256sum -c -
ENV HOME=/home/jenkins AGENT_WORKDIR=/home/jenkins/agent
COPY --chmod=755 agent.sh /usr/local/bin/onec-agent
WORKDIR /home/jenkins/agent
USER jenkins
ENTRYPOINT ["/usr/bin/tini","-g","--","onec-agent"]
CMD ["inbound"]

FROM agent AS with-coverage
COPY --from=coverage /opt/coverage /opt/coverage
COPY --from=coverage /opt/debug /opt/debug
ENV EDT_LOCATION=/opt/debug PATH=/opt/coverage/bin:${PATH}

FROM with-coverage AS full
# Графические сеансы CI по умолчанию изолированы. noVNC включается отдельно.
ENV ONEC_NEST_VNC=0 ONEC_AGENT_FULL=1
USER root
# Агент и usr1cv8 используют одни каталоги платформы. UID агента фиксирован и в Pod, и в Swarm.
RUN usermod -aG grp1cv8 jenkins \
 && install -d -o jenkins -g jenkins -m 0700 /home/jenkins/.1C /home/jenkins/.1cv8 \
 && chmod g+rwx /var/1C/licenses /workspace
USER jenkins
RUN test -s "$VANESSA_AUTOMATION" && command -v 1cv8 && command -v x11vnc \
 && vrunner --version && Coverage41C --help

FROM agent AS standalone
