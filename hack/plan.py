"""Render an offline installation plan. Never print unfiltered Helm manifests."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

import yaml
from cube.preflight import images

ROOT = Path(__file__).resolve().parents[1]


def mode_source(files):
    source = "values.yaml"
    for path in files:
        values = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
        env = values.get("kubecube", {}).get("env", {})
        if "wardenRegisterModeEnable" in env:
            source = path.name
    return source


def plan(files, namespace, release, upgrade=False):
    args = ["helm", "template", release, str(ROOT), "--namespace", namespace]
    for path in files:
        args.extend(["-f", str(path)])
    if upgrade:
        args.append("--is-upgrade")
    args.extend(["--set", "operatorPreview=true"])
    result = subprocess.run(args, capture_output=True, text=True, encoding="utf-8")
    if result.returncode:
        if "Set global.nodeIP" in result.stderr:
            raise ValueError("Set global.nodeIP in your environment overlay to a reachable node.")
        raise ValueError("Helm could not render the plan. Check layer order, certificate and credential settings with helm lint locally.")
    preview = next(doc["data"] for doc in yaml.safe_load_all(result.stdout)
                   if doc and doc["kind"] == "ConfigMap" and doc["metadata"]["name"] == "kubecube-operator-preview")
    lines = [preview["plan"].strip()]
    if "wardenRegisterModeEnable=" in lines[0]:
        lines.append("Registration setting from " + mode_source(files))
    target = preview["registry"].split("/")[0]
    refs = sorted(set(images({"manifest": result.stdout})))
    for ref in refs:
        if not re.fullmatch(r"[a-zA-Z0-9_./:@-]+", ref) or ("@" in ref and "@sha256:" not in ref):
            raise ValueError("Invalid image reference. Check the image overlays.")
        prefix = ref.split("/")[0]
        host = prefix if "/" in ref and ("." in prefix or ":" in prefix or prefix == "localhost") else "docker.io"
        lines.append(f"{'external' if host != target else 'target'} {host} {ref}")
    return lines


def schemas(folder):
    result = {}
    for path in sorted(Path(folder).rglob("*.yaml")):
        for doc in yaml.safe_load_all(path.read_text(encoding="utf-8")):
            if doc and doc.get("kind") == "CustomResourceDefinition":
                result[doc["metadata"]["name"]] = doc["spec"]
    if not result:
        raise ValueError("No CRDs found. Provide the extracted previous chart crds/ directory.")
    return result


def migrations(previous, current):
    before, after = schemas(previous), schemas(current)
    for name in sorted(set(before) | set(after)):
        if name not in before:
            yield f"New type {name}"
        elif name not in after:
            yield f"Retired type, review stored instances {name}"
        elif before[name] != after[name]:
            yield f"Review migration before upgrade {name}"


def members(inventory, target):
    # An explicit inventory avoids treating a successful pivot upgrade as
    # evidence that a member or its webhook has also been upgraded.
    for name, installed in sorted(inventory.items()):
        status = "current" if installed == target else "pending"
        yield f"Member {name} {status} (installed {installed or 'unknown'}, target {target})"


def uninstall_commands(releases, context, webhooks=None):
    """Preview only. A stale Warden validator can block Hotplug deletion."""
    import shlex

    matches = [release for release in releases if re.match(r"^kubecube-\d", release["chart"])]
    targets = {"warden-validating-webhook-configuration": "warden",
               "kubecube-validating-webhook-configuration": "kubecube"}
    if webhooks is not None and not isinstance(webhooks.get("items"), list):
        raise ValueError("Expected a ValidatingWebhookConfiguration list from the reviewed context.")
    for release in matches:
        namespace = release["namespace"]
        if webhooks is not None:
            if sum(item["namespace"] == namespace for item in matches) != 1:
                raise ValueError("Multiple KubeCube releases share a namespace. Verify webhook ownership manually.")
            for hook in webhooks["items"]:
                name = hook["metadata"]["name"]
                if name not in targets:
                    continue
                validators = hook.get("webhooks", [])
                if not validators:
                    raise ValueError("Empty webhook configuration. Verify ownership before uninstall.")
                for validator in validators:
                    client = validator["clientConfig"]
                    service = client.get("service") or {}
                    if ("url" in client or service.get("name") != targets[name]
                            or service.get("namespace") != namespace):
                        raise ValueError("Webhook target mismatch. Review the selected release and namespace.")
                yield shlex.join(["kubectl", "--context", context, "delete",
                                  "validatingwebhookconfiguration", name])
        yield shlex.join(["helm", "uninstall", release["name"], "--namespace", namespace,
                          "--kube-context", context])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("-f", "--values", type=Path, action="append", default=[])
    parser.add_argument("-n", "--namespace", default="kubecube-system")
    parser.add_argument("--release", default="kubecube")
    parser.add_argument("--upgrade", action="store_true")
    parser.add_argument("--previous-crds", type=Path)
    parser.add_argument("--members", type=Path, help="JSON map of member names to installed chart versions")
    parser.add_argument("--releases", type=Path, help="helm list -A -o json output for uninstall discovery")
    parser.add_argument("--webhooks", type=Path, help="ValidatingWebhookConfiguration inventory for uninstall")
    parser.add_argument("--context", help="reviewed context for the release inventory")
    args = parser.parse_args()
    if args.releases:
        if not args.context:
            parser.error("Specify --context for the reviewed release inventory.")
        hooks = json.loads(args.webhooks.read_text()) if args.webhooks else None
        commands = list(uninstall_commands(json.loads(args.releases.read_text()), args.context, hooks))
        if hooks is None:
            print("Webhook ownership unknown. Collect --webhooks before removing the backend.")
        if not commands:
            parser.error("No KubeCube release found. Check the selected context and permissions.")
        print("Preview only. Verify the release, associated webhooks and backups before uninstall.")
        print(*commands, sep="\n")
        return
    output = plan(args.values, args.namespace, args.release, args.upgrade)
    if args.previous_crds:
        output.extend(migrations(args.previous_crds, ROOT / "crds"))
    elif args.upgrade:
        output.append("CRD migration unknown. Supply --previous-crds with the prior chart's crds directory.")
    if args.members:
        version = yaml.safe_load((ROOT / "Chart.yaml").read_text())["version"]
        output.extend(members(json.loads(args.members.read_text()), version))
    elif args.upgrade:
        output.append("Member versions unknown. Supply --members with the installed chart versions.")
    print(*output, sep="\n")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, yaml.YAMLError, KeyError, AttributeError, StopIteration) as exc:
        # YAML and Helm errors may include credential text.
        sys.exit(str(exc) if type(exc) == ValueError else "Check the input paths, YAML, JSON and local Helm installation.")
