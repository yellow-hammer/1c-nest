"""Сверка сборки, Docker, Kubernetes и CI без обращения к реестру."""
import contextlib
import io
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import nest


def pod_of(resource):
    spec = resource["spec"]
    return spec if resource["kind"] == "Pod" else spec["template"]["spec"]


def check():
    for image, profile in {**nest.IMAGES, **nest.LOCAL}.items():
        secret = ["--secret", "credentials"] if profile.secret else []
        params = ["--prefix", "docker.io/owner", "--workspace", "src"]
        opts = nest.parse(["kube", *params, *secret, image])
        resource = nest.kube(opts)
        pod = pod_of(resource)
        assert resource["kind"] == ("Pod" if profile.port else "Job")
        assert pod["imagePullSecrets"] == [{"name": "ghcr"}]
        assert pod["automountServiceAccountToken"] is False
        containers = pod["containers"]
        assert opts.ref == f"docker.io/owner/{image}:{profile.tag}"
        assert opts.ref in {c["image"] for c in containers}
        assert all(c["image"].startswith("docker.io/owner/") for c in containers)
        if opts.http:
            assert len(containers) == 2 and "ports" not in containers[0]
            assert containers[1]["ports"] == [{"containerPort": 8766}]
            assert all(m["name"] != "project" for m in containers[1]["volumeMounts"])
        local = pod_of(nest.kube(nest.parse(["kube", "--local", *secret, image])))
        assert "imagePullSecrets" not in local
        assert all(c["imagePullPolicy"] == "Never" for c in local["containers"])
        auth = ["--secret", __file__] if secret and not opts.plugin else []
        cmd, env = nest.docker(nest.parse(["docker", "--local", *auth, image]))
        if image == "mcp-http":
            assert cmd[1] == "compose" and env["MCP_HTTP_TAG"] == profile.tag
        else:
            assert cmd[1:5] == ["run", "--rm", "--pull", "never"]
            assert cmd[cmd.index(nest.parse(["docker", *auth, image]).ref) + 1:] == opts.args
        if opts.plugin:
            assert cmd[cmd.index("--network") + 1] == "none"
        print("---")
        print(json.dumps(resource))
    for argv in (["kube", "postgres"], ["kube", "client-vnc"], ["docker", "client-xfce"],
                 ["kube", "--secret", "token", "--tag", "2025.2", "edt-mcp"],
                 ["kube", "--secret", "token", "--env", "override", "edt-codepilot"]):
        with contextlib.redirect_stderr(io.StringIO()):
            try:
                nest.parse(argv)
            except SystemExit as error:
                assert error.code == 2
            else:
                raise AssertionError(argv)
    v2 = nest.parse(["kube", "--tag", "8.3.27-vrunner2-vnc", "vrunner"])
    assert v2.args == ["version"]
    args = ["infobase", "init", "--ibconnection", "/F/tmp/with space"]
    assert nest.parse(["docker", "vrunner", *args]).args == args
    assert pod_of(nest.kube(nest.parse(["kube", "vrunner", *args])))["containers"][0]["args"] == args


def select(refs):
    # В каждой группе берём основной тег пакета. MCP HTTP проверяется вместе с EDT.
    for ref in refs:
        image, tag = ref.strip().split("/")[-1].split(":")
        profile = nest.IMAGES[image]
        if image == "mcp-http" or "-" in tag:
            continue
        if tag != profile.tag and not tag.startswith(profile.tag + "."):
            continue
        secret = "mcp" if profile == nest.MCP else "pg" if image == "postgres" else "vnc" if profile.secret else "-"
        print(image, tag, "pod" if profile.port else "job", secret)


if __name__ == "__main__":
    if sys.argv[1:] == ["select"]:
        select(sys.stdin)
    else:
        check()
