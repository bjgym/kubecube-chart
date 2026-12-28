"""Check the Cube release, AgentEnv service identity and Linux/AMD64 images."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import subprocess
import sys
import tarfile

import yaml


HERE = Path(__file__).resolve().parent
VALUES = HERE.parents[1] / "values"
VERSION = "1.1.49-cube.13"
CHART = HERE / f"kubecube-{VERSION}.tgz"
SOURCE_CHARTS = ("kubecube-1.1.48", "kubecube-1.1.49-cube.1", "kubecube-1.1.49-cube.2",
                 "kubecube-1.1.49-cube.2.wp5.ai.d9bf7b0",
                 "kubecube-1.1.49-cube.2.wp5.ai.d9bf7b0.front.9fa4e65",
                 "kubecube-1.1.49-cube.3", "kubecube-1.1.49-cube.4", "kubecube-1.1.49-cube.5",
                 "kubecube-1.1.49-cube.6", "kubecube-1.1.49-cube.7", "kubecube-1.1.49-cube.8",
                 "kubecube-1.1.49-cube.9", "kubecube-1.1.49-cube.10", "kubecube-1.1.49-cube.11", "kubecube-1.1.49-cube.12", CHART.stem)
MANAGED_SECRET = "agentenv-orchestrator-keys"
SUPPORTED_PLATFORMS = ("linux/amd64", "linux/arm64")
CUBE_PLATFORMS = ("linux/amd64",)
OCI_DIGEST = re.compile(r"^sha256:[0-9a-f]{64}$")


def kubectl(*args):
    context = os.environ.get("EXPECTED_CUBE_CONTEXT")
    pin = ["--context", context] if context else []
    return subprocess.check_output(["kubectl", *pin, *args], stderr=subprocess.PIPE)


def helm(*args):
    command = ["helm", *args, "--kube-context", os.environ["EXPECTED_CUBE_CONTEXT"],
               "--namespace", "kubecube-system", "-o", "json"]
    try:
        return json.loads(subprocess.check_output(command, stderr=subprocess.PIPE))
    except (OSError, subprocess.CalledProcessError, ValueError):
        # A template error can include a rendered credential or reused value.
        sys.exit(f"Helm {args[0]} failed. Check release access, the compatibility package "
                 "and the two overlays. No upgrade was applied. " + GUIDE)


def check_helm_support():
    try:
        help_text = subprocess.check_output(
            ["helm", "upgrade", "--help"], text=True, stderr=subprocess.PIPE)
    except (OSError, subprocess.CalledProcessError):
        sys.exit("Cannot inspect Helm upgrade options. " + GUIDE)
    if not all(flag in help_text for flag in ("--dry-run", "--hide-secret", "--atomic")):
        sys.exit("Use Helm 3 with --dry-run=server, --hide-secret and --atomic support. "
                 "No dry run was attempted. " + GUIDE)


def warn_architecture():
    # The optional node inventory must not demand broader permissions.
    try:
        response = kubectl("get", "nodes", "-o", "jsonpath={.items[*].status.nodeInfo.architecture}")
        architectures = response.decode().split()
    except (OSError, subprocess.CalledProcessError, UnicodeError):
        return
    if architectures and "amd64" not in architectures:
        print("Warning: no AMD64 node reported. Registry checks cover linux/amd64 only. "
              "Confirm scheduling compatibility before any upgrade.", file=sys.stderr)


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
    # Kubernetes accepts tag@digest. Skopeo accepts the digest alone.
    path, separator, digest = ref.partition("@")
    if separator:
        repository, slash, image = path.rpartition("/")
        ref = repository + slash + image.split(":", 1)[0] + "@" + digest
    result = subprocess.run(
        ["skopeo", "--command-timeout", "25s", "--override-os", "linux",
         "--override-arch", "amd64", "inspect", "--config", "docker://" + ref],
        capture_output=True,
    )
    if result.returncode:
        reason = result.stderr.lower()
        for marker, explanation in (
            (b"manifest unknown", "manifest unknown"),
            (b"unauthorized", "registry authentication required"),
            (b"denied", "registry access denied"),
            (b"certificate", "registry certificate verification failed"),
            (b"timeout", "registry timed out"),
            (b"deadline exceeded", "registry timed out"),
            (b"no such host", "registry DNS lookup failed"),
            (b"eof", "registry connection closed before response (EOF)"),
        ):
            if marker in reason:
                return explanation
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
        overlay = yaml.safe_load((VALUES / "envs/cube.yaml").read_text())
        sources = overlay["agentenv"]["local"].get("aiSourceNamespaces", [])
        for variable, expected in (("AGENTENV_AI_LOCAL_POOL", ["true"]),
                                   ("AGENTENV_AI_SOURCE_NAMESPACES", [",".join(sources)] if sources else [])):
            if [e.get("value") for e in env if e["name"] == variable] != expected:
                sys.exit(f"Expected {variable} to match the Cube managed AI pool configuration.")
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
            subprocess.run(["kubectl", "--context", os.environ.get("EXPECTED_CUBE_CONTEXT", ""),
                            "get", "namespace", namespace, "-o", "name"], check=True)
        print("AgentEnv managed identity OK. Shared namespaces:", ", ".join(targets) or "(none)")
        return
    # Return only a presence flag. Never print credential values.
    result = kubectl(
        "-n", "kubecube-system", "get", "secret", name,
        "-o", "go-template={{if and .data.CUBE_SERVICE_ACCESS_KEY .data.CUBE_SERVICE_SECRET_KEY}}ok{{end}}",
    )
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
    try:
        actual = subprocess.check_output(["kubectl", "config", "current-context"], text=True,
                                         stderr=subprocess.PIPE).strip()
    except (subprocess.CalledProcessError, OSError):
        sys.exit("Cannot verify the selected kubeconfig context. " + GUIDE)
    if os.environ.get("HELM_KUBEAPISERVER") or os.environ.get("HELM_KUBECONTEXT", expected) != expected:
        sys.exit("Remove conflicting Helm target overrides and verify the Cube context. " + GUIDE)
    if actual != expected:
        sys.exit("Cube context mismatch. " + GUIDE)
    profile = VALUES / "profiles/pivot-full.yaml"
    overlay = VALUES / "envs/cube.yaml"
    if not all(path.is_file() for path in (profile, overlay, CHART)):
        sys.exit("Missing compatibility package or required values file. " + GUIDE)
    # Check the embedded chart identity even if the file has been renamed.
    try:
        with tarfile.open(CHART, mode="r:gz") as archive:
            metadata = archive.getmember("kubecube/Chart.yaml")
            if not metadata.isfile() or metadata.size > 1024 * 1024:
                raise ValueError()
            packaged = yaml.safe_load(archive.extractfile(metadata))
            if packaged["name"] != "kubecube" or packaged["version"] != VERSION:
                raise ValueError()
    except (OSError, tarfile.TarError, EOFError, KeyError, ValueError, TypeError, yaml.YAMLError):
        sys.exit(f"Expected the kubecube {VERSION} compatibility package. " + GUIDE)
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
    if (not isinstance(releases, list) or len(releases) != 1
            or not isinstance(releases[0], dict) or releases[0].get("status") != "deployed"):
        sys.exit("Expected a deployed kubecube release in kubecube-system. " + GUIDE)
    current = releases[0]
    if (current.get("name") != "kubecube" or current.get("namespace") != "kubecube-system"
            or current.get("chart") not in SOURCE_CHARTS):
        sys.exit(f"Expected one of {', '.join(SOURCE_CHARTS)} on kubecube-system/kubecube. " + GUIDE)
    raw_revision = str(current.get("revision", ""))
    if not raw_revision.isdecimal() or int(raw_revision) < 59:
        sys.exit("Expected Cube revision >= 59. " + GUIDE)
    revision = int(raw_revision)
    print(f"Current chart {current['chart']}, revision {revision}")
    check_helm_support()
    warn_architecture()

    # Keep the simulated release in memory. Never log rendered values or Secrets.
    release = helm(
        "upgrade", "kubecube", str(CHART), "--reuse-values",
        "-f", str(VALUES / "profiles/pivot-full.yaml"),
        "-f", str(VALUES / "envs/cube.yaml"),
        "--no-hooks", "--atomic", "--timeout", "20m", "--dry-run=server", "--hide-secret",
    )
    if (not isinstance(release, dict) or release.get("version") != revision + 1
            or release.get("name") != "kubecube" or release.get("namespace") != "kubecube-system"
            or not release.get("manifest")):
        sys.exit("Unexpected dry-run release, namespace or revision. " + GUIDE)
    refs = sorted(set(images(release)))
    if not refs:
        sys.exit("No images found in the dry run. " + GUIDE)
    try:
        check_agentenv(release["manifest"])
        tool_source = check_tool_source(release["manifest"])
    except SystemExit as error:
        sys.exit(f"{error.code} {GUIDE}")
    if tool_source:
        print(f"Tool source bootstrap: {tool_source}")
    with ThreadPoolExecutor(max_workers=4) as pool:
        errors = [(ref, err) for ref, err in zip(refs, pool.map(check, refs)) if err]
    for ref, err in errors:
        print(ref, err, file=sys.stderr)
    print(f"linux/amd64: {len(refs) - len(errors)}/{len(refs)}")
    if errors:
        print("Resolve image access or compatibility before upgrading. " + GUIDE, file=sys.stderr)
    return int(bool(errors))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, subprocess.CalledProcessError, KeyError, ValueError, TypeError, yaml.YAMLError):
        sys.exit("Unable to verify the release. Check kubectl, Skopeo, access and the overlay files. " + GUIDE)
