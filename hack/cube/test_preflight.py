"""Offline regression checks for the shared runtime service identity."""

import json
import subprocess
import unittest
from unittest.mock import patch

import yaml

import preflight


def render(chart, *options, managed=True):
    root = preflight.VALUES.parent
    # Simulate the existing release's local-mode defaults without a kubeconfig.
    return subprocess.check_output([
        "helm", "template", "kubecube", str(chart), "-n", "kubecube-system",
        "-f", str(root / "values.yaml"),
        "-f", str(preflight.VALUES / "profiles/pivot-full.yaml"),
        "-f", str(preflight.VALUES / "envs/cube.yaml"),
        "--set", "global.nodeIP=192.0.2.10,agentenv.mcpEnvironmentSecret.key=environment.key",
        "--set", "agentenv.local.enabled=true,agentenv.local.namespacePool[0]=agentenv-isolated-0",
        "--set", "agentenv.local.workspace.project=,agentenv.local.workspace.tenant=",
        "--set", "agentenv.local.pool.networkPolicy.enabled=false,agentenv.local.pool.quota.pods=10",
        "--set", "agentenv.local.pool.limitRange.default.cpu=100m",
        "--show-only", "templates/agentenv/deployment.yaml",
        *(["--show-only", "templates/agentenv/identity.yaml"] if managed else []),
        *options,
    ], text=True, stderr=subprocess.PIPE)


class AgentEnvTest(unittest.TestCase):
    def test_external_secret(self):
        for chart in (preflight.CHART, preflight.VALUES.parent):
            with self.subTest(chart=chart):
                manifest = render(chart, "--set", "agentenv.cubeServiceAccount.existingSecret=external",
                                  managed=False)
                self.assertFalse("agentenv-orchestrator-token" in manifest)
                with patch.object(subprocess, "check_output", return_value=b"ok"):
                    preflight.check_agentenv(manifest)
                    with self.assertRaisesRegex(SystemExit, "required Secret key"):
                        preflight.check_agentenv(manifest.replace("CUBE_SERVICE_SECRET_KEY", "OTHER"))
                with patch.object(subprocess, "check_output", return_value=b""):
                    with self.assertRaisesRegex(SystemExit, "missing or empty"):
                        preflight.check_agentenv(manifest)

    def test_managed_identity_and_namespace_grants(self):
        for chart in (preflight.CHART, preflight.VALUES.parent):
            for namespaces in (["mesh-runtime"], ["mesh-runtime", "second"], ["second"], []):
                with self.subTest(chart=chart, namespaces=namespaces):
                    manifest = render(chart, "--set-json",
                                      "agentenv.cubeServiceAccount.sharedNamespaces=" + json.dumps(namespaces))
                    docs = list(yaml.safe_load_all(manifest))
                    self.assertFalse("agentenv-orchestrator-token" in manifest)
                    user, = [d["metadata"]["name"] for d in docs if d["kind"] == "User"]
                    key, = [d for d in docs if d["kind"] == "Key"]
                    secret, = [d for d in docs if d["kind"] == "Secret"]
                    self.assertEqual(secret["metadata"]["name"], preflight.MANAGED_SECRET)
                    self.assertEqual(key["spec"]["user"], user)
                    pair = secret["stringData"]
                    self.assertTrue(pair["CUBE_SERVICE_ACCESS_KEY"] == key["metadata"]["name"])
                    self.assertTrue(pair["CUBE_SERVICE_SECRET_KEY"] == key["spec"]["secretKey"])
                    for kind in ("Role", "RoleBinding"):
                        objects = [d for d in docs if d["kind"] == kind]
                        self.assertCountEqual([o["metadata"]["namespace"] for o in objects], namespaces)
                        for obj in objects:
                            self.assertEqual(obj["metadata"]["name"], user)
                            if kind == "RoleBinding":
                                self.assertEqual(obj["subjects"][0]["name"], user)
                                self.assertEqual(obj["roleRef"]["kind"], "Role")
                    with patch.object(subprocess, "run") as get_namespace:
                        preflight.check_agentenv(manifest)
                        self.assertEqual(get_namespace.call_count, len(namespaces))

    def test_invalid_namespaces(self):
        for names in ('["mesh","mesh"]', '["*"]', '["kubecube-system"]', '["kube-system"]'):
            with self.subTest(names=names), self.assertRaises(subprocess.CalledProcessError):
                render(preflight.CHART, "--set-json", "agentenv.cubeServiceAccount.sharedNamespaces=" + names)
