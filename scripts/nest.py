#!/usr/bin/env python3
"""Запуск одного компонента в Docker или вывод манифеста Kubernetes в stdout."""
import argparse
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
import sys


@dataclass(frozen=True)
class Image:
    tag: str
    args: tuple = ()
    port: int = 0
    secret: str = ""


PLATFORM = "8.3.27"
EDT = "2026.1"
OSCRIPT = "2.2.1"
DESKTOP = Image(PLATFORM, port=6080, secret="VNC_PASSWORD_FILE")
MCP = Image(EDT, port=8766, secret="MCP_TOKEN_FILE")
PASSWORD = "/run/secrets/password"
IMAGES = {
    "onescript": Image(OSCRIPT, ("oscript", "-version")),
    "downloader": Image("latest", ("help",)),
    "ci": Image(OSCRIPT, ("yard", "--version")),
    "gitsync": Image("3.9.2", ("--version",)),
    "jdk": Image("25", ("javac", "-version")),
    "s6-overlay": Image("3.2.3.2", ("sh", "-ec", "test -x /command/s6-svstat")),
    "oscript-utils": Image(OSCRIPT, ("vrunner", "--version")),
    "jenkins": Image(OSCRIPT, ("inbound", "-version")),
    "postgres": Image("17.11", port=5432, secret="POSTGRES_PASSWORD_FILE"),
    "executor": Image("3.0.2.2", ("--help",)),
    "server": Image(PLATFORM, port=1545),
    "server32": Image(PLATFORM, port=1545),
    "web": Image(PLATFORM, port=8080),
    "platform": Image(PLATFORM, ("ibcmd", "--version")),
    "sonar-scanner": Image(PLATFORM, ("--version",)),
    "thin-client": Image(PLATFORM),
    "client-vnc": DESKTOP,
    "client-xfce": DESKTOP,
    "rac-gui": DESKTOP,
    "test-utils": Image(PLATFORM, ("vrunner", "--version")),
    "vrunner": Image(PLATFORM, ("--version",)),
    "edt": Image(EDT, ("-version",)),
    "edt-vrunner": Image(EDT, ("--version",)),
    "coverage": Image(EDT, ("--help",)),
    "edt-desktop": Image(EDT, port=6080, secret="VNC_PASSWORD_FILE"),
    "edt-mcp": MCP,
    "edt-codepilot": MCP,
    "mcp-http": Image("1", port=8766, secret="MCP_TOKEN_FILE"),
}
# Отдельная локальная сборка со своим дистрибутивом.
LOCAL = {"elementscript": Image("10.0.4", ("--help",))}


def parse(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["list", "docker", "kube"])
    parser.add_argument("--prefix", default=os.environ.get("IMAGE_PREFIX", "ghcr.io/yellow-hammer/1c-nest"))
    parser.add_argument("--tag")
    parser.add_argument("--name")
    parser.add_argument("--local", action="store_true", help="брать образ с узла без pull")
    parser.add_argument("--workspace", help="каталог Docker или PVC Kubernetes для /workspace")
    parser.add_argument("--secret", help="файл Docker или Secret Kubernetes с ключом password")
    parser.add_argument("--env", help="env-файл Docker или имя Secret для envFrom")
    parser.add_argument("--pull-secret", default="ghcr", help="пустая строка для открытого реестра")
    parser.add_argument("--port", type=int, help="опубликовать на 127.0.0.1 в Docker")
    if argv == ["list"]:
        return parser.parse_args(argv)
    parser.add_argument("image", choices=[*IMAGES, *LOCAL])
    parser.add_argument("args", nargs=argparse.REMAINDER)
    opt = parser.parse_args(argv)
    opt.profile = (IMAGES | LOCAL)[opt.image]
    opt.name = opt.name or opt.image
    opt.tag = opt.tag or opt.profile.tag
    opt.prefix = opt.prefix.rstrip("/")
    opt.ref = f"{opt.prefix}/{opt.image}:{opt.tag}"
    if not re.fullmatch(r"[a-z0-9][a-z0-9._:/-]*", opt.prefix) or not re.fullmatch(r"[\w][\w.-]*", opt.tag, re.ASCII):
        parser.error("некорректный префикс или тег")
    opt.plugin = opt.image in ("edt-mcp", "edt-codepilot")
    opt.http = opt.image == "mcp-http" or (opt.plugin and opt.mode == "kube")
    if opt.http and (opt.args or opt.env):
        parser.error("для MCP по HTTP используйте --secret без дополнительных аргументов и окружения")
    if opt.mode == "kube" and opt.image == "edt-mcp" and not re.match(r"^2026\.1([._]|$)", opt.tag):
        parser.error("для DitriX в Kubernetes используйте EDT 2026.1")
    if opt.port is not None and (opt.mode != "docker" or not opt.profile.port or opt.plugin or not 1 <= opt.port <= 65535):
        parser.error("--port ожидает порт Docker от 1 до 65535 для сетевой службы")
    opt.variables = {}
    if opt.profile.secret and not (opt.plugin and opt.mode == "docker"):
        if not opt.secret:
            parser.error("укажите --secret")
        opt.variables[opt.profile.secret] = PASSWORD
    elif opt.secret:
        parser.error("этот режим не использует --secret")
    if opt.image in ("test-utils", "vrunner"):
        opt.variables["ONEC_NEST_VNC"] = "0"
    opt.check_client = opt.image == "thin-client" and not opt.args
    if not opt.args:
        opt.args = list(opt.profile.args)
        if opt.image == "vrunner" and "-vrunner2" in opt.tag:
            opt.args = ["version"]
        if opt.check_client:
            opt.args = ["-ec", "cd /opt/1cv8/current && test -x 1cv8c && "
                        "LD_LIBRARY_PATH=$PWD ldd 1cv8c >/tmp/deps && ! grep 'not found' /tmp/deps"]
    return opt


def docker(opt):
    if opt.http:
        compose = Path(__file__).resolve().parents[1] / "deploy/compose.mcp.yaml"
        env = dict(os.environ, IMAGE_PREFIX=opt.prefix, MCP_HTTP_TAG=opt.tag,
                   MCP_TOKEN_FILE=str(Path(opt.secret).resolve(strict=True)), MCP_PORT=str(opt.port or 8765))
        if opt.workspace:
            env["MCP_WORKSPACE"] = str(Path(opt.workspace).resolve(strict=True))
        return ["docker", "compose", "-f", str(compose), "-p", opt.name, "up", "--pull",
                "never" if opt.local else "missing"], env
    cmd = ["docker", "run", "--rm"]
    if opt.local:
        cmd.extend(["--pull", "never"])
    if opt.image == "server32":
        cmd.extend(["--platform", "linux/386"])
    if opt.plugin:
        cmd.extend(["--network", "none", "-i", "--hostname", "localhost"])
    if opt.port:
        cmd.extend(["-p", f"127.0.0.1:{opt.port}:{opt.profile.port}"])
    if opt.env:
        cmd.extend(["--env-file", opt.env])
    for key, value in opt.variables.items():
        cmd.extend(["-e", f"{key}={value}"])
    if opt.secret:
        cmd.extend(["--mount", f"type=bind,src={Path(opt.secret).resolve(strict=True)},dst={PASSWORD},readonly"])
    if opt.workspace:
        cmd.extend(["--mount", f"type=bind,src={Path(opt.workspace).resolve(strict=True)},dst=/workspace", "-w", "/workspace"])
    if opt.check_client:
        cmd.extend(["--entrypoint", "sh"])
    return [*cmd, opt.ref, *opt.args], None


def kube(opt):
    policy = "Never" if opt.local else "IfNotPresent"
    port = opt.profile.port
    main = dict(name=opt.image, image=opt.ref, imagePullPolicy=policy)
    pod = dict(restartPolicy="Never", automountServiceAccountToken=False, containers=[main],
               nodeSelector={"kubernetes.io/os": "linux", "kubernetes.io/arch": "amd64"})
    if not opt.local and opt.pull_secret:
        pod["imagePullSecrets"] = [{"name": opt.pull_secret}]
    if opt.args:
        main["args"] = opt.args
    if opt.check_client:
        main["command"] = ["sh"]
    if opt.env:
        main["envFrom"] = [{"secretRef": {"name": opt.env}}]
    if opt.secret:
        pod["volumes"] = [dict(name="credentials", secret=dict(secretName=opt.secret,
                           items=[dict(key="password", path="password")]))]
        main["volumeMounts"] = [dict(name="credentials", mountPath="/run/secrets", readOnly=True)]
    variables = opt.variables.copy()
    listener = main
    if opt.http:
        if opt.image == "mcp-http":
            main.update(name="edt-mcp", image=f"{opt.prefix}/edt-mcp:{EDT}")
        variables["MCP_TRANSPORT"] = "pod"
        pod["securityContext"] = dict(fsGroup=10001, runAsUser=10001, runAsGroup=10001)
        pod["volumes"].append(dict(name="socket", emptyDir={}))
        main["volumeMounts"].append(dict(name="socket", mountPath="/run/mcp"))
        main["readinessProbe"] = {"exec": {"command": ["test", "-S", "/run/mcp/edt.sock"]}}
        listener = dict(name="http", image=f"{opt.prefix}/mcp-http:{opt.tag if opt.image == 'mcp-http' else '1'}",
                        imagePullPolicy=policy, volumeMounts=main["volumeMounts"].copy(),
                        env=[dict(name="MCP_TOKEN_FILE", value=PASSWORD), dict(name="MCP_SERVER_PORT", value=str(port))])
        pod["containers"].append(listener)
    if variables:
        main["env"] = [dict(name=key, value=value) for key, value in variables.items()]
    if opt.workspace:
        pod.setdefault("volumes", []).append(dict(name="project", persistentVolumeClaim=dict(claimName=opt.workspace)))
        main.setdefault("volumeMounts", []).append(dict(name="project", mountPath="/workspace"))
        main["workingDir"] = "/workspace"
    metadata = dict(name=opt.name)
    if port:
        listener["ports"] = [dict(containerPort=port)]
        listener["readinessProbe"] = dict(tcpSocket=dict(port=port), periodSeconds=3)
        return dict(apiVersion="v1", kind="Pod", metadata=metadata, spec=pod)
    return dict(apiVersion="batch/v1", kind="Job", metadata=metadata,
                spec=dict(backoffLimit=0, template=dict(spec=pod)))


def main(argv):
    opt = parse(argv)
    if opt.mode == "list":
        for name, profile in IMAGES.items():
            print(f"{name}:{profile.tag}", "Pod" if profile.port else "Job")
    elif opt.mode == "docker":
        cmd, env = docker(opt)
        return subprocess.call(cmd, env=env)
    else:
        print(json.dumps(kube(opt), indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
