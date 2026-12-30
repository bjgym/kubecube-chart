"""Check the enabled Cube Cloud IDE rollout without modifying the cluster."""

import argparse
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import yaml


CHART = Path(__file__).resolve().parents[2]
NAMESPACE = "kubecube-system"


def require(ok, field):
    if not ok:
        raise SystemExit(f"Cloud IDE check failed: {field}")


def run(*args):
    try:
        return subprocess.check_output(args, text=True, stderr=subprocess.PIPE, timeout=60)
    except (OSError, UnicodeError, subprocess.SubprocessError):
        # A Helm failure may include parts of the rendered release.
        raise SystemExit(f"Cloud IDE check failed: {args[0]}") from None


def rollout_ok(item):
    status = item["status"]
    count = item["spec"].get("replicas", 1)
    if count < 1 or status.get("observedGeneration") != item["metadata"]["generation"]:
        return False
    if any(status.get(k) != count for k in ("replicas", "readyReplicas", "updatedReplicas")):
        return False
    if status.get("unavailableReplicas", 0):
        return False
    if item["kind"] == "StatefulSet":
        return (status.get("currentReplicas") == count and bool(status.get("currentRevision"))
                and status["currentRevision"] == status.get("updateRevision"))
    return item["kind"] == "Deployment" and status.get("availableReplicas") == count


def named(entries, name):
    matches = [e for e in entries if e["name"] == name]
    require(len(matches) == 1, name)
    return matches[0]


def ide_settings(container):
    settings = {}
    for entry in container["env"]:
        key = entry["name"]
        if key.startswith(("AGENTENV_CLOUD_IDE_", "AGENTENV_WORKSPACE_")):
            require("valueFrom" not in entry and key not in settings, key)
            # Kubernetes omits an empty literal value when serializing EnvVar.
            settings[key] = entry.get("value", "")
    return settings


class ConsoleEntry(HTMLParser):
    def __init__(self):
        super().__init__()
        self.sources = []

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "script" and attrs.get("type") == "module" and attrs.get("src"):
            self.sources.append(attrs["src"])


def verify_frontend(read, prefix="/"):
    # Check the Vite entry served by this release, not old chunks left on disk.
    html = ConsoleEntry()
    html.feed(read("index.html"))
    html.close()
    require(len(html.sources) == 1, "frontend module entrypoint")
    src = html.sources[0]
    # Kubernetes rewrites absolute URLs under the Service proxy. Only fetch
    # the local Vite entry, never an arbitrary path supplied by the page.
    path = src.removeprefix(prefix) if src.startswith(prefix) else src.removeprefix("/")
    require(re.fullmatch(r"(?:public/)?assets/index-[a-zA-Z0-9_-]+\.js", path), "frontend entrypoint path")
    bundle = read(path)
    for marker in ("agentenv-cloud-ide-", "/ide/vscode/start", "/ide/vscode/stop", "/ide/vscode/ticket"):
        require(marker in bundle, f"frontend missing Cloud IDE marker {marker}")


def verify_served_frontend(context, nginx):
    tls = any(port["name"] == "https" for port in nginx.get("ports", []))
    service = "https:frontend-nodeport:https" if tls else "frontend-nodeport:http"
    prefix = f"/api/v1/namespaces/{NAMESPACE}/services/{service}/proxy/"

    def read(path):
        return run("kubectl", "--context", context, "get", "--raw", prefix + path)

    verify_frontend(read, prefix)


def verify(items, overlay, rendered):
    pods = {}
    for item in items:
        name = item["metadata"]["name"]
        require(rollout_ok(item), f"rollout {name}")
        if item["kind"] == "Deployment":
            pods[name] = item["spec"]["template"]["spec"]

    images = overlay["global"]["images"]
    agent = overlay["agentenv"]
    require(agent["cloudIDE"]["enabled"] is True, "cloudIDE.enabled")
    require(agent["toolsInitImage"] == images["agentenv"], "toolsInitImage")
    require(agent["toolsRuntimeImage"] == images["agentenvRuntimeUbuntu"], "toolsRuntimeImage")
    tools = agent.get("toolSource", {}).get("nameOverride") or "agentenv-tools"

    def check_pin(field, actual, key):
        expected = images[key]
        require(re.fullmatch(r"[^@\s]+:[^:@/\s]+@sha256:[0-9a-f]{64}", expected)
                and actual == expected, field)

    for name in ("frontend", "agentenv", tools):
        require(name in pods, name)
    main = named(pods["agentenv"]["containers"], "agentenv")
    nginx = named(pods["frontend"]["containers"], "nginx")
    init = named(pods[tools]["initContainers"], "export-tool-source")
    runtime = named(pods[tools]["containers"], "agentenv-tools")
    check_pin("frontend/nginx", nginx["image"], "frontend")
    check_pin("agentenv", main["image"], "agentenv")
    check_pin("toolsInitImage", init["image"], "agentenv")
    check_pin("toolsRuntimeImage", runtime["image"], "agentenvRuntimeUbuntu")
    for field, key in (("ENVD_IMAGE", "envd"), ("AGENTENV_RUNTIME_IMAGE", "agentenvRuntimeUbuntu"),
                       ("IDE_VSCODE_IMAGE", "agentenvIdeVscode"), ("AGENTENV_ASSISTANT_IMAGE", "agentenv")):
        check_pin(field, named(main["env"], field).get("value"), key)

    actual = ide_settings(main)
    expected = ide_settings(named(rendered["spec"]["template"]["spec"]["containers"], "agentenv"))
    require(expected.get("AGENTENV_CLOUD_IDE_ENABLED") == "true", "AGENTENV_CLOUD_IDE_ENABLED")
    for key in sorted(actual.keys() | expected.keys()):
        require(actual.get(key) == expected.get(key), key)
    return nginx


def release_revision(context, version):
    releases = json.loads(run("helm", "list", "--kube-context", context, "--namespace",
                              NAMESPACE, "--filter", "^kubecube$", "-o", "json"))
    require(len(releases) == 1 and releases[0]["name"] == "kubecube"
            and releases[0]["namespace"] == NAMESPACE and releases[0]["status"] == "deployed"
            and releases[0]["chart"] == version and releases[0].get("revision"), "kubecube release")
    return releases[0]["revision"]


def main():
    context = os.environ.get("EXPECTED_CUBE_CONTEXT", "").strip()
    require(context, "EXPECTED_CUBE_CONTEXT")
    require(run("kubectl", "config", "current-context").strip() == context, "current-context")
    overlay = CHART / "values/envs/cube.yaml"
    try:
        chart = yaml.safe_load((CHART / "Chart.yaml").read_text())
        values = yaml.safe_load(overlay.read_text())
        version = f"{chart['name']}-{chart['version']}"
        revision = release_revision(context, version)
        rendered = yaml.safe_load(run("helm", "template", "kubecube", str(CHART), "-n", NAMESPACE,
                                      "-f", str(CHART / "values/profiles/pivot-full.yaml"), "-f", str(overlay),
                                      "--show-only", "templates/agentenv/deployment.yaml"))
        items = json.loads(run("kubectl", "--context", context, "--namespace", NAMESPACE,
                               "get", "deployments,statefulsets", "-o", "json"))["items"]
        nginx = verify(items, values, rendered)
        verify_served_frontend(context, nginx)
        require(release_revision(context, version) == revision, "kubecube revision changed during verification")
    except (OSError, ValueError, KeyError, TypeError, AttributeError, yaml.YAMLError):
        raise SystemExit("Cloud IDE check failed: invalid chart or command output") from None
    print(f"Cloud IDE rollout and frontend markers OK for {version}, revision {revision}, {len(items)} workloads")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--frontend-root", type=Path, help="only check a local built console directory, without cluster access")
    root = parser.parse_args().frontend_root
    if root is None:
        main()
    else:
        try:
            verify_frontend(lambda path: (root / path).read_text(encoding="utf-8"))
        except (OSError, UnicodeError):
            raise SystemExit("Cloud IDE check failed: cannot read frontend assets") from None
        print("Local frontend Cloud IDE markers OK. Cluster not checked.")
