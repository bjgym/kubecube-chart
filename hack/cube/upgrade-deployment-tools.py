"""Add the Deployment approval tool and optional AgentSession gateway to Cube v1 CRDs.

Run before the Helm upgrade. The default performs server dry runs only.
Pass --apply to write the same version-guarded patches after all previews pass.
"""

import argparse
import json
from pathlib import Path
import subprocess
import sys

import yaml

import preflight


GROUP = "app.kubecube.io"
NEW_TOOL = "request_create_deployment"
OLD_TOOLS = {"request_scale_workload", "request_set_container_image",
             "request_restart_workload", "request_delete_workload"}
# Paths relative to the v1 OpenAPI root properties. Avoid matching an enum
# based on its contents alone, especially on locally extended installations.
PATHS = {
    "agentsessions": (
        "spec/properties/tools/items",
        "spec/properties/modificationApproval/properties/allowedTools/items",
        "spec/properties/modificationApproval/properties/defaultApprovedMembers/items/properties/tools/items",
    ),
    "agentpermissions": ("spec/properties/tools/items",),
    "modificationapprovalpolicies": ("spec/properties/allowedTools/items",),
    "modificationrequests": (
        "spec/properties/operation/properties/tool",
        "status/properties/defaultApproval/properties/tool",
    ),
    "permissionrequests": ("spec/properties/tools/items",),
}


def v1_properties(plural, crd):
    spec = crd["spec"]
    if (crd["apiVersion"] != "apiextensions.k8s.io/v1" or crd["kind"] != "CustomResourceDefinition"
            or crd["metadata"]["name"] != f"{plural}.{GROUP}" or spec["group"] != GROUP
            or spec["names"]["plural"] != plural or spec["scope"] != "Namespaced"):
        raise ValueError(f"Unexpected CRD identity for {plural}")
    versions = [(i, v) for i, v in enumerate(spec["versions"]) if v["name"] == "v1"]
    if len(versions) != 1 or versions[0][1]["served"] is not True:
        raise ValueError(f"Expected exactly one served v1 schema on {plural}")
    index, version = versions[0]
    root = version["schema"]["openAPIV3Schema"]["properties"]
    prefix = f"/spec/versions/{index}/schema/openAPIV3Schema/properties"
    return prefix, root


def enums(plural, crd):
    """Return only the reviewed v1 ToolName paths and their current values."""
    prefix, root = v1_properties(plural, crd)
    result = {}
    for path in PATHS[plural]:
        node = root
        for part in path.split("/"):
            if not isinstance(node, dict) or part not in node:
                raise ValueError(f"Missing ToolName schema on {plural} at {path}")
            node = node[part]
        values = node.get("enum") if isinstance(node, dict) else None
        if (not isinstance(values, list) or node.get("type") != "string"
                or not all(isinstance(v, str) and v for v in values)
                or len(set(values)) != len(values) or not OLD_TOOLS.issubset(values)):
            raise ValueError(f"Unexpected ToolName enum on {plural} at {path}")
        result[f"{prefix}/{path}/enum"] = values
    return result


def gateway_properties(crd):
    prefix, root = v1_properties("agentsessions", crd)
    spec = root["spec"]
    if (spec.get("type") != "object" or not isinstance(spec.get("properties"), dict)
            or "agentEnvGateway" in spec.get("required", [])):
        raise ValueError("Expected an optional spec.agentEnvGateway on agentsessions")
    return prefix + "/spec/properties/agentEnvGateway", spec["properties"]


def chart_gateway():
    """Load the complete field from the chart, including nested constraints."""
    bundle = Path(__file__).resolve().parents[2] / "crds/crds.yaml"
    documents = [doc for doc in bundle.read_text(encoding="utf-8").split("\n---")
                 if f"  name: agentsessions.{GROUP}\n" in doc]
    if len(documents) != 1:
        raise ValueError("Expected exactly one AgentSession CRD in the chart")
    _, props = gateway_properties(yaml.safe_load(documents[0]))
    gateway = props.get("agentEnvGateway")
    if not isinstance(gateway, dict) or gateway.get("type") != "object":
        raise ValueError("Missing chart spec.agentEnvGateway schema")
    return gateway


def fields(plural, crd):
    current = enums(plural, crd)
    if plural == "agentsessions":
        path, props = gateway_properties(crd)
        if "agentEnvGateway" in props:
            current[path] = props["agentEnvGateway"]
    return current


def read(plural):
    return json.loads(preflight.kubectl("get", "crd", f"{plural}.{GROUP}", "-o", "json"))


def plan(plural, crd):
    current = enums(plural, crd)
    version = crd["metadata"]["resourceVersion"]
    if not isinstance(version, str) or not version:
        raise ValueError(f"Missing resourceVersion for {plural}")
    expected = {path: values if NEW_TOOL in values else values + [NEW_TOOL]
                for path, values in current.items()}
    additions = [{"op": "add", "path": path + "/-", "value": NEW_TOOL}
                 for path, values in current.items() if NEW_TOOL not in values]
    if plural == "agentsessions":
        path, props = gateway_properties(crd)
        gateway = chart_gateway()
        if "agentEnvGateway" not in props:
            additions.append({"op": "add", "path": path, "value": gateway})
        elif props["agentEnvGateway"] != gateway:
            raise ValueError("Conflicting spec.agentEnvGateway schema on agentsessions")
        expected[path] = gateway
    if not additions:
        return [], expected
    return [{"op": "test", "path": "/metadata/resourceVersion", "value": version}, *additions], expected


def patch(plural, operations, expected, dry_run):
    name = f"{plural}.{GROUP}"
    flags = ["--dry-run=server"] if dry_run else []
    result = preflight.kubectl("patch", "crd", name, "--type=json", "-p",
                               json.dumps(operations), *flags, "-o", "json")
    if fields(plural, json.loads(result)) != expected:
        raise ValueError(f"Patched fields differ from the plan on {name}")
    print(f"{name} {'dry-run' if dry_run else 'applied'} ({len(operations) - 1} additions)")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--apply", action="store_true", help="write patches after all server previews succeed")
    args = parser.parse_args(argv)
    preflight.check_target()
    plans = {plural: plan(plural, read(plural)) for plural in PATHS}
    for plural, (operations, expected) in plans.items():
        if operations:
            patch(plural, operations, expected, dry_run=True)
        else:
            print(f"{plural}.{GROUP} already current")
    if not args.apply:
        print("Dry run complete. No CRD was changed.")
        return
    for plural, (operations, expected) in plans.items():
        if operations:
            patch(plural, operations, expected, dry_run=False)
    for plural, (_, expected) in plans.items():
        if fields(plural, read(plural)) != expected:
            raise ValueError(f"Schema verification failed on {plural}")
    print("Verified all five Cube CRDs.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.CalledProcessError, KeyError, TypeError, ValueError, yaml.YAMLError) as error:
        # Do not print kubectl command output or the raw schema.
        detail = str(error) if type(error) is ValueError else type(error).__name__
        sys.exit(f"Cube CRD verification failed ({detail}). Check live CRDs and rerun the dry run.")
