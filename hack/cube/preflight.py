"""Check the Cube release, AgentEnv service identity and Linux/AMD64 images."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import subprocess
import sys

import yaml


HERE = Path(__file__).resolve().parent
VALUES = HERE.parents[1] / "values"
CHART = HERE / "kubecube-1.1.47.tgz"
MANAGED_SECRET = "agentenv-orchestrator-keys"
SUPPORTED_PLATFORMS = ("linux/amd64", "linux/arm64")
CUBE_PLATFORMS = ("linux/amd64",)
OCI_DIGEST = re.compile(r"^sha256:[0-9a-f]{64}$")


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


def tool_source_config(manifest):
    for obj in yaml.safe_load_all(manifest):
        if not obj or obj.get("kind") != "ConfigMap":
            continue
        data = obj.get("data") or {}
        if "source.json" in data:
            try:
                return json.loads(data["source.json"])
            except (TypeError, ValueError):
                sys.exit("Invalid tool source source.json.")
    return None


def check_tool_source_config(config):
    if not isinstance(config, dict):
        sys.exit("Invalid tool source configuration.")
    egress = config.get("egress") or {}
    if not isinstance(egress, dict):
        sys.exit("Invalid tool source egress configuration.")
    policy = egress.get("policy")
    if policy not in (None, "", "curated-v1"):
        sys.exit(f"Unsupported tool source egress policy: {policy}")
    bootstrap = config.get("bootstrap") or {}
    if not isinstance(bootstrap, dict):
        sys.exit("Invalid tool source bootstrap configuration.")
    raw_mode = bootstrap.get("mode", "online")
    mode = str(raw_mode or "").strip().lower() or "online"
    if mode not in ("online", "offline"):
        sys.exit(f"Invalid tool source bootstrap mode: {raw_mode}")

    platforms = bootstrap.get("platforms") or []
    if not isinstance(platforms, list) or any(not isinstance(p, str) for p in platforms):
        sys.exit("Tool source platforms must be a list of platform names.")
    if platforms:
        if len(set(platforms)) != len(platforms):
            sys.exit("Tool source platforms contain duplicates.")
        for platform in platforms:
            if platform not in SUPPORTED_PLATFORMS:
                sys.exit(f"Unsupported tool source platform: {platform}")
        if set(platforms) != set(CUBE_PLATFORMS):
            sys.exit("Cube tool source platforms must be linux/amd64.")

    source = str(bootstrap.get("source") or "").strip()
    if not source:
        # Legacy v1 releases use presets and do not pin an OCI index.
        return f"v1 ({mode})"
    if not platforms:
        sys.exit("Explicit v2 tool source requires target platforms.")
    catalog = str(bootstrap.get("catalog") or "").strip()
    if not catalog:
        sys.exit("Explicit v2 tool source requires a catalog revision.")

    if source == "oci":
        if mode != "online":
            sys.exit("OCI tool source requires online mode.")
        oci = bootstrap.get("oci") or {}
        if not isinstance(oci, dict):
            sys.exit("Invalid tool source OCI configuration.")
        repository = str(oci.get("repository") or "").strip()
        if not repository:
            sys.exit("OCI tool source requires a repository.")
        digest = oci.get("digest")
        if not isinstance(digest, str) or not OCI_DIGEST.fullmatch(digest):
            sys.exit("OCI tool source requires a pinned sha256 index digest.")
        return f"oci ({mode}, {','.join(platforms)}, {catalog})"

    if source == "file":
        if mode != "offline":
            sys.exit("File tool source requires offline mode.")
        if not str(bootstrap.get("importClaim") or "").strip():
            sys.exit("File tool source requires an importClaim.")
        import_file = str(bootstrap.get("importFile") or "").strip()
        if not import_file:
            sys.exit("File tool source requires an importFile.")
        path = PurePosixPath(import_file)
        if path.is_absolute() or PureWindowsPath(import_file).drive or "\\" in import_file or ".." in path.parts:
            sys.exit("File tool source importFile must be a relative path.")
        oci = bootstrap.get("oci") or {}
        digest = oci.get("digest") if isinstance(oci, dict) else None
        if digest and (not isinstance(digest, str) or not OCI_DIGEST.fullmatch(digest)):
            sys.exit("Invalid tool source OCI digest.")
        return f"file ({mode}, {','.join(platforms)}, {catalog})"

    sys.exit(f"Unknown tool source bootstrap source: {source}")


def check_tool_source(manifest):
    config = tool_source_config(manifest)
    if config is None:
        return None
    return check_tool_source_config(config)


GUIDE = "For other environments use README.md > Layered deployment."


def check_target():
    expected = os.environ.get("EXPECTED_CUBE_CONTEXT")
    if not os.environ.get("KUBECONFIG") or not expected:
        sys.exit("Set KUBECONFIG and EXPECTED_CUBE_CONTEXT to the reviewed Cube target. " + GUIDE)
    actual = subprocess.check_output(["kubectl", "config", "current-context"], text=True).strip()
    if actual != expected:
        sys.exit("Cube context mismatch. " + GUIDE)
    profile = VALUES / "profiles/pivot-full.yaml"
    overlay = VALUES / "envs/cube.yaml"
    if not all(path.is_file() for path in (profile, overlay, CHART)):
        sys.exit("Missing compatibility package or required values file. " + GUIDE)
    try:
        full = yaml.safe_load(profile.read_text(encoding="utf-8"))
        cube = yaml.safe_load(overlay.read_text(encoding="utf-8"))
        if (str(full["global"]["componentsEnable"]["agentenv"]).lower() != "true"
                or str(full["kubecube"]["env"]["wardenRegisterModeEnable"]).lower() != "true"
                or str(cube["kubecube"]["env"]["wardenRegisterModeEnable"]).lower() != "false"):
            raise ValueError()
    except (yaml.YAMLError, KeyError, TypeError, ValueError):
        sys.exit("Check the pivot-full.yaml and Cube-specific cube.yaml overlays. " + GUIDE)
    print(f"Context {actual}, kubecube-system/kubecube, overlays {profile.name}, {overlay.name}")


def main():
    check_target()
    releases = helm("list", "--filter", "^kubecube$")
    if len(releases) != 1 or releases[0]["status"] != "deployed":
        sys.exit("Expected a deployed kubecube release in kubecube-system.")
    current = releases[0]
    revision = int(current["revision"])
    if (current.get("name") != "kubecube" or current.get("namespace") != "kubecube-system"
            or current["chart"] != CHART.stem or revision < 32):
        sys.exit("Expected kubecube-1.1.47 revision >= 32 on kubecube-system/kubecube. " + GUIDE)
    print(f"Current chart {CHART.stem}, revision {revision}")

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
    tool_source = check_tool_source(release["manifest"])
    if tool_source:
        print(f"Tool source bootstrap: {tool_source}")
    with ThreadPoolExecutor(max_workers=4) as pool:
        errors = [(ref, err) for ref, err in zip(refs, pool.map(check, refs)) if err]
    for ref, err in errors:
        print(ref, err, file=sys.stderr)
    print(f"linux/amd64: {len(refs) - len(errors)}/{len(refs)}")
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main())
