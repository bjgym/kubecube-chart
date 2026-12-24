"""Check the Cube release, AgentEnv service identity and Linux/AMD64 images."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import subprocess
import sys

import yaml


HERE = Path(__file__).resolve().parent
VALUES = HERE.parents[1] / "values"
CHART = HERE / "kubecube-1.1.47.tgz"
MANAGED_SECRET = "agentenv-orchestrator-keys"


def helm(*args):
    command = ["helm", *args, "--namespace", "kubecube-system", "-o", "json"]
    return json.loads(subprocess.check_output(command))


def images(release):
    documents = [release["manifest"]]
    for hook in release.get("hooks", []):
        if {"pre-upgrade", "post-upgrade"}.intersection(hook["events"]):
            documents.append(hook["manifest"])

    for document in documents:
        for obj in yaml.safe_load_all(document):
            if not obj:
                continue
            if obj["kind"] == "ConfigMap" and obj["metadata"]["name"] == "local-path-config":
                spec = yaml.safe_load(obj["data"]["helperPod.yaml"])["spec"]
            elif obj["kind"] in {"Deployment", "StatefulSet", "DaemonSet", "Job"}:
                spec = obj["spec"]["template"]["spec"]
            else:
                continue
            for container in spec.get("initContainers", []) + spec["containers"]:
                yield container["image"]
                # AgentEnv and Cube also launch workloads from these references.
                for env in container.get("env", []):
                    if env["name"].endswith("_IMAGE") and env.get("value"):
                        yield env["value"]


def check(ref):
    result = subprocess.run(
        ["skopeo", "--command-timeout", "25s", "--override-os", "linux",
         "--override-arch", "amd64", "inspect", "--config", "docker://" + ref],
        capture_output=True,
    )
    if result.returncode:
        if b"manifest unknown" in result.stderr.lower():
            return "manifest unknown"
        return "registry check failed"
    config = json.loads(result.stdout)
    if (config.get("os"), config.get("architecture")) != ("linux", "amd64"):
        return "no linux/amd64 image"
    return None


def check_agentenv(manifest):
    objects = [obj for obj in yaml.safe_load_all(manifest) if obj]
    deployment = next((obj for obj in objects
                       if obj and obj["kind"] == "Deployment" and obj["metadata"]["name"] == "agentenv"), None)
    if not deployment:
        sys.exit("Missing AgentEnv deployment.")
    containers = deployment["spec"]["template"]["spec"]["containers"]
    env = next((c.get("env", []) for c in containers if c["name"] == "agentenv"), [])
    refs = {e["name"]: e.get("valueFrom", {}).get("secretKeyRef", {}) for e in env}
    name = refs.get("CUBE_SERVICE_ACCESS_KEY", {}).get("name")
    for key in ("CUBE_SERVICE_ACCESS_KEY", "CUBE_SERVICE_SECRET_KEY"):
        ref = refs.get(key, {})
        if not name or ref.get("name") != name or ref.get("key") != key or ref.get("optional"):
            sys.exit(f"AgentEnv must reference {name}/{key} as a required Secret key.")
    if name == MANAGED_SECRET:
        users = [o["metadata"]["name"] for o in objects if o["kind"] == "User"
                 and o["metadata"]["name"].startswith("agentenv-orchestrator-")]
        if len(users) != 1 or not any(o["kind"] == "Key" and o["spec"].get("user") == users[0]
                                      and o["spec"].get("secretKey") for o in objects):
            sys.exit("AgentEnv managed user or key missing.")
        user = users[0]
        targets = [o["metadata"]["namespace"] for o in objects if o["kind"] == "RoleBinding"
                   and o["roleRef"]["kind"] == "Role" and o["roleRef"]["name"] == user
                   and any(s["kind"] == "User" and s["name"] == user for s in o["subjects"])]
        for namespace in targets:
            subprocess.run(["kubectl", "get", "namespace", namespace, "-o", "name"], check=True)
        print("AgentEnv managed identity OK. Shared namespaces:", ", ".join(targets) or "(none)")
        return
    # Return only a presence flag. Never print credential values.
    result = subprocess.check_output([
        "kubectl", "-n", "kubecube-system", "get", "secret", name,
        "-o", "go-template={{if and .data.CUBE_SERVICE_ACCESS_KEY .data.CUBE_SERVICE_SECRET_KEY}}ok{{end}}",
    ])
    if result != b"ok":
        sys.exit(f"AgentEnv service keys are missing or empty in {name}.")
    print("AgentEnv service Secret references and key presence: OK")


def main():
    if not os.environ.get("KUBECONFIG"):
        sys.exit("Set KUBECONFIG to the Cube cluster configuration.")
    releases = helm("list", "--filter", "^kubecube$")
    if len(releases) != 1 or releases[0]["status"] != "deployed":
        sys.exit("Expected a deployed kubecube release in kubecube-system.")
    current = releases[0]
    revision = int(current["revision"])
    if current["chart"] != CHART.stem or revision < 32:
        sys.exit("Cube release changed. Review the upgrade against the current revision.")

    # Keep the simulated release in memory. Never log rendered values or Secrets.
    release = helm(
        "upgrade", "kubecube", str(CHART), "--reuse-values",
        "-f", str(VALUES / "profiles/pivot-full.yaml"),
        "-f", str(VALUES / "envs/cube.yaml"),
        "--atomic", "--timeout", "20m", "--dry-run=server", "--hide-secret",
    )
    refs = sorted(set(images(release)))
    if not refs or release["version"] != revision + 1:
        sys.exit("Unexpected dry-run result. Check the Cube release.")
    check_agentenv(release["manifest"])
    with ThreadPoolExecutor(max_workers=4) as pool:
        errors = [(ref, err) for ref, err in zip(refs, pool.map(check, refs)) if err]
    for ref, err in errors:
        print(ref, err, file=sys.stderr)
    print(f"linux/amd64: {len(refs) - len(errors)}/{len(refs)}")
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main())
