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


def render_tool_source(chart, *options):
    root = preflight.VALUES.parent
    return subprocess.check_output([
        "helm", "template", "kubecube", str(chart), "-n", "kubecube-system",
        "-f", str(root / "values.yaml"),
        "-f", str(preflight.VALUES / "profiles/pivot-full.yaml"),
        "-f", str(preflight.VALUES / "envs/cube.yaml"),
        "--show-only", "templates/agentenv/tool-source.yaml",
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


def tool_source_config(egress=None, **overrides):
    bootstrap = {
        "mode": "online",
        "source": "oci",
        "catalog": "devtools-v2-m1",
        "platforms": ["linux/amd64"],
        "oci": {
            "repository": "docker-hub.gitee.work/gitee-test/agentenv-mise",
            "digest": "sha256:" + "a" * 64,
            "existingSecret": "agentenv-mise-pull",
        },
        "importClaim": "",
        "importFile": "",
    }
    bootstrap.update(overrides)
    config = {
        "enabled": True,
        "bootstrap": bootstrap,
        "egress": {"allowPublic": True, "policy": "curated-v1"},
    }
    if egress is not None:
        config["egress"] = egress
    return config


class ToolSourceTest(unittest.TestCase):
    def test_cube_values_keep_legacy_v1_and_amd64(self):
        manifest = render_tool_source(preflight.VALUES.parent)
        config = preflight.tool_source_config(manifest)
        self.assertEqual(config["bootstrap"]["source"], "")
        self.assertEqual(config["bootstrap"]["platforms"], ["linux/amd64"])
        self.assertEqual(config["bootstrap"]["oci"]["repository"], "")
        self.assertEqual(config["bootstrap"]["oci"]["digest"], "")
        self.assertIn("v1", preflight.check_tool_source(manifest))

    def test_explicit_v2_oci_render(self):
        manifest = render_tool_source(
            preflight.VALUES.parent,
            "--set", "agentenv.toolSource.bootstrap.source=oci",
            "--set", "agentenv.toolSource.bootstrap.mode=online",
            "--set", "agentenv.toolSource.bootstrap.catalog=devtools-v2-m1",
            "--set-json", 'agentenv.toolSource.bootstrap.platforms=["linux/amd64"]',
            "--set", "agentenv.toolSource.bootstrap.oci.repository=docker-hub.gitee.work/gitee-test/agentenv-mise",
            "--set", "agentenv.toolSource.bootstrap.oci.digest=sha256:" + "a" * 64,
            "--set", "agentenv.toolSource.bootstrap.oci.existingSecret=agentenv-mise-pull",
        )
        config = preflight.tool_source_config(manifest)
        self.assertEqual(config["bootstrap"]["source"], "oci")
        self.assertEqual(config["bootstrap"]["oci"]["digest"], "sha256:" + "a" * 64)
        self.assertIn("oci", preflight.check_tool_source(manifest))

    def test_explicit_v2_oci_validation(self):
        bad = {
            "missing digest": (tool_source_config(oci={"repository": "repo"}), "pinned sha256 index digest"),
            "placeholder digest": (tool_source_config(oci={"repository": "repo", "digest": "sha256:<index-digest>"}),
                                   "pinned sha256 index digest"),
            "short digest": (tool_source_config(oci={"repository": "repo", "digest": "sha256:" + "a" * 63}),
                             "pinned sha256 index digest"),
            "uppercase digest": (tool_source_config(oci={"repository": "repo", "digest": "sha256:" + "A" * 64}),
                                 "pinned sha256 index digest"),
            "missing repository": (tool_source_config(oci={"digest": "sha256:" + "a" * 64}), "requires a repository"),
            "offline oci": (tool_source_config(mode="offline"), "requires online mode"),
            "missing platforms": (tool_source_config(platforms=[]), "requires target platforms"),
            "duplicate platforms": (tool_source_config(platforms=["linux/amd64", "linux/amd64"]),
                                    "contain duplicates"),
            "arm64 cube platform": (tool_source_config(platforms=["linux/arm64"]),
                                    "must be linux/amd64"),
            "unsupported platform": (tool_source_config(platforms=["windows/amd64"]),
                                     "Unsupported tool source platform"),
            "missing catalog": (tool_source_config(catalog=""), "requires a catalog revision"),
            "unknown source": (tool_source_config(source="docker"), "Unknown tool source bootstrap source"),
            "invalid mode": (tool_source_config(mode="always"), "Invalid tool source bootstrap mode"),
            "invalid egress policy": (tool_source_config(egress={"policy": "public"}), "Unsupported tool source egress policy"),
        }
        for name, (config, message) in bad.items():
            with self.subTest(case=name), self.assertRaisesRegex(SystemExit, message):
                preflight.check_tool_source_config(config)

    def test_explicit_v2_file_validation(self):
        valid = tool_source_config(
            source="file", mode="offline",
            oci={"repository": "", "digest": "", "existingSecret": ""},
            importClaim="agentenv-tools-import", importFile="index.json",
        )
        self.assertIn("file", preflight.check_tool_source_config(valid))
        bad = {
            "online file": (tool_source_config(source="file",
                                               oci={"repository": "", "digest": "", "existingSecret": ""},
                                               importClaim="claim", importFile="index.json"), "requires offline mode"),
            "missing claim": (tool_source_config(source="file", mode="offline", importClaim="",
                                                 importFile="index.json"), "requires an importClaim"),
            "missing file": (tool_source_config(source="file", mode="offline", importClaim="claim",
                                                importFile=""), "requires an importFile"),
            "absolute file": (tool_source_config(source="file", mode="offline", importClaim="claim",
                                                 importFile="/index.json"), "relative path"),
            "parent file": (tool_source_config(source="file", mode="offline", importClaim="claim",
                                               importFile="../index.json"), "relative path"),
        }
        for name, (config, message) in bad.items():
            with self.subTest(case=name), self.assertRaisesRegex(SystemExit, message):
                preflight.check_tool_source_config(config)

    def test_legacy_v1_configuration(self):
        for platforms in ([], ["linux/amd64"]):
            with self.subTest(platforms=platforms):
                config = tool_source_config(source="", platforms=platforms, catalog="default-v1", presets=["java@21"])
                self.assertIn("v1", preflight.check_tool_source_config(config))

    def test_missing_tool_source_config_is_skipped(self):
        self.assertIsNone(preflight.check_tool_source(
            "apiVersion: v1\nkind: Service\nmetadata:\n  name: agentenv-tools\n",
        ))
