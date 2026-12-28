"""Offline tests for the additive Cube tool and gateway CRD migration."""

import copy
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

import yaml


SCRIPT = Path(__file__).with_name("upgrade-deployment-tools.py")
SPEC = importlib.util.spec_from_file_location("upgrade_deployment_tools", SCRIPT)
upgrade = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(upgrade)


def pointer(crd, path):
    node = crd
    for part in path.strip("/").split("/"):
        node = node[int(part)] if isinstance(node, list) else node[part]
    return node


def session_spec(crd):
    version = next(v for v in crd["spec"]["versions"] if v["name"] == "v1")
    return version["schema"]["openAPIV3Schema"]["properties"]["spec"]


class DeploymentToolUpgradeTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Use the actual chart paths. Only load the reviewed app CRDs, leaving
        # unrelated historical CRD documents out of this migration.
        bundle = (SCRIPT.parents[2] / "crds/crds.yaml").read_text(encoding="utf-8")
        cls.current = {}
        for document in bundle.split("\n---"):
            for plural in upgrade.PATHS:
                if f"  name: {plural}.{upgrade.GROUP}\n" in document:
                    cls.current[plural] = yaml.safe_load(document)

    def setUp(self):
        self.assertEqual(set(self.current), {"agentsessions", "agentpermissions", "permissionrequests",
                                            "modificationapprovalpolicies", "modificationrequests"})
        self.live = copy.deepcopy(self.current)
        self.requests = []
        for plural, obj in self.live.items():
            obj["metadata"]["resourceVersion"] = "47"
            for values in upgrade.enums(plural, obj).values():
                values.remove(upgrade.NEW_TOOL)
                values.append("existing_site_extension")
            # This unrelated enum must never be widened by a recursive search.
            properties = obj["spec"]["versions"][0]["schema"]["openAPIV3Schema"]["properties"]
            properties["unrelated"] = {"type": "string", "enum": sorted(upgrade.OLD_TOOLS)}
        self.original = copy.deepcopy(self.live)

    def kubectl(self, action, kind, name, *args):
        self.assertEqual(kind, "crd")
        plural = name.split(".")[0]
        self.assertEqual(name, f"{plural}.{upgrade.GROUP}")
        obj = self.live[plural]
        if action == "get":
            return json.dumps(obj)
        self.assertEqual(action, "patch")
        self.assertIn("--type=json", args)
        dry = "--dry-run=server" in args
        operations = json.loads(args[args.index("-p") + 1])
        self.assertEqual(operations[0], {"op": "test", "path": "/metadata/resourceVersion", "value": "47"})
        self.assertEqual(obj["metadata"]["resourceVersion"], "47")
        self.requests.append((plural, dry))
        result = copy.deepcopy(obj)
        for operation in operations[1:]:
            self.assertEqual(operation["op"], "add")
            if operation["path"].endswith("/agentEnvGateway"):
                self.assertEqual(plural, "agentsessions")
                props = pointer(result, operation["path"].rsplit("/", 1)[0])
                self.assertNotIn("agentEnvGateway", props)
                props["agentEnvGateway"] = operation["value"]
                continue
            self.assertEqual(operation["value"], upgrade.NEW_TOOL)
            self.assertTrue(operation["path"].endswith("/enum/-"))
            pointer(result, operation["path"][:-2]).append(operation["value"])
        if not dry:
            result["metadata"]["resourceVersion"] = "48"
            self.live[plural] = result
        return json.dumps(result)

    def invoke(self, *args, kubectl=None):
        with patch.object(upgrade.preflight, "check_target") as guard, \
                patch.object(upgrade.preflight, "kubectl", side_effect=kubectl or self.kubectl), \
                patch("sys.stdout", new_callable=io.StringIO):
            upgrade.main(list(args))
            guard.assert_called_once_with()

    def test_dry_run_and_idempotent_append_preserve_live_extensions(self):
        self.invoke()
        self.assertEqual(self.live, self.original)
        self.assertEqual(self.requests, [(k, True) for k in upgrade.PATHS])
        self.requests.clear()
        self.invoke("--apply")
        self.assertEqual(self.requests, [(k, dry) for dry in (True, False) for k in upgrade.PATHS])
        additions = 0
        for plural, expected in self.original.items():
            expected["metadata"]["resourceVersion"] = "48"
            for values in upgrade.enums(plural, expected).values():
                values.append(upgrade.NEW_TOOL)
                additions += 1
        self.assertEqual(additions, 8)
        self.assertEqual(self.live, self.original)
        self.requests.clear()
        self.invoke("--apply")
        self.assertEqual(self.requests, [])

    def test_gateway_only_added_to_served_v1_and_rechecked(self):
        for plural, obj in self.live.items():
            for values in upgrade.enums(plural, obj).values():
                values.append(upgrade.NEW_TOOL)
        sessions = self.live["agentsessions"]
        expected = session_spec(sessions)["properties"].pop("agentEnvGateway")
        sessions["spec"]["versions"].insert(0, {"name": "v1beta1", "served": False})
        original = copy.deepcopy(self.live)
        self.invoke()
        self.assertEqual(self.live, original)
        self.assertEqual(self.requests, [("agentsessions", True)])
        self.requests.clear()
        self.invoke("--apply")
        self.assertEqual(self.requests, [("agentsessions", True), ("agentsessions", False)])
        original["agentsessions"]["metadata"]["resourceVersion"] = "48"
        session_spec(original["agentsessions"])["properties"]["agentEnvGateway"] = expected
        self.assertEqual(self.live, original)
        self.requests.clear()
        self.invoke("--apply")
        self.assertEqual(self.requests, [])

    def test_conflicting_gateway_stops_before_any_patch(self):
        spec = session_spec(self.live["agentsessions"])
        gateway = spec["properties"]["agentEnvGateway"]
        for conflict in (None, {"type": "string"}, dict(gateway, required=["scope"])):
            spec["properties"]["agentEnvGateway"] = conflict
            with self.assertRaisesRegex(ValueError, "agentEnvGateway"):
                self.invoke("--apply")
        del spec["properties"]["agentEnvGateway"]
        spec.setdefault("required", []).append("agentEnvGateway")
        with self.assertRaisesRegex(ValueError, "agentEnvGateway"):
            self.invoke("--apply")
        self.assertEqual(self.requests, [])

    def test_gateway_must_survive_preview_and_readback(self):
        del session_spec(self.live["agentsessions"])["properties"]["agentEnvGateway"]
        for stage in ("patch", "get"):
            def stripped(action, kind, name, *args):
                result = json.loads(self.kubectl(action, kind, name, *args))
                if action == stage and name.startswith("agentsessions.") and self.requests:
                    session_spec(result)["properties"].pop("agentEnvGateway", None)
                return json.dumps(result)

            self.requests.clear()
            with self.assertRaises(ValueError):
                self.invoke("--apply", kubectl=stripped)
            self.assertEqual(self.requests[0], ("agentsessions", True))
            self.assertEqual(len(self.requests), 1 if stage == "patch" else 10)

    def test_unknown_shape_stops_before_writes(self):
        plural = "permissionrequests"
        for missing in (True, False):
            obj = copy.deepcopy(self.original[plural])
            path = next(iter(upgrade.enums(plural, obj)))
            if missing:
                del pointer(obj, path.rsplit("/", 1)[0])["enum"]
            else:
                pointer(obj, path).remove("request_delete_workload")
            self.live[plural] = obj
            with self.assertRaisesRegex(ValueError, plural):
                self.invoke("--apply")
            self.assertEqual(self.requests, [])

    def test_failed_final_preview_prevents_all_writes(self):
        def refused(action, kind, name, *args):
            if action == "patch" and name.startswith("permissionrequests."):
                raise subprocess.CalledProcessError(1, ["kubectl"])
            return self.kubectl(action, kind, name, *args)

        with self.assertRaises(subprocess.CalledProcessError):
            self.invoke("--apply", kubectl=refused)
        self.assertEqual(len(self.requests), 4)
        self.assertTrue(all(dry for _, dry in self.requests))
        self.assertEqual(self.live, self.original)

    def test_guard_and_final_readback(self):
        with patch.object(upgrade.preflight, "check_target", side_effect=SystemExit), \
                patch.object(upgrade.preflight, "kubectl") as command, self.assertRaises(SystemExit):
            upgrade.main(["--apply"])
        command.assert_not_called()

        def stale(action, kind, name, *args):
            if action == "get" and len(self.requests) == 10:
                return json.dumps(self.original[name.split(".")[0]])
            return self.kubectl(action, kind, name, *args)

        with self.assertRaisesRegex(ValueError, "verification failed"):
            self.invoke("--apply", kubectl=stale)


if __name__ == "__main__":
    unittest.main()
