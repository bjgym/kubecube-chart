"""Offline Helm, migration inventory and protected upgrade tests."""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import yaml
import plan
from cube import preflight


class PlanTest(unittest.TestCase):
    def preview(self, role, extra=None, upgrade=False):
        with tempfile.TemporaryDirectory() as directory:
            overlay = Path(directory) / "test.yaml"
            overlay.write_text(yaml.safe_dump(extra or {}), encoding="utf-8")
            env = "member-cluster" if role == "member" else "vm-local"
            files = [plan.ROOT / f"values/profiles/{role}.yaml",
                     plan.ROOT / f"values/envs/{env}.yaml", overlay]
            return "\n".join(plan.plan(files, "test", "kubecube", upgrade))

    def test_arm64_network_overlay_survives_global_tag_updates(self):
        path = plan.ROOT / "values/envs/parallels-arm64-network.yaml"
        values = yaml.safe_load(path.read_text(encoding="utf-8"))
        names = ("frontend", "netmgmt")
        values["global"]["images"] = {name: f"{name}:old" for name in names}
        rendered = self.preview("pivot-full", values, upgrade=True)
        for name in names:
            ref = values[name]["image"]
            self.assertRegex(ref, rf"/{name}:[^@]+-arm64@sha256:[a-f0-9]{{64}}$")
            self.assertIn(ref, rendered)
            self.assertNotIn(f"/{name}:old", rendered)

    def test_roles(self):
        with self.assertRaisesRegex(ValueError, "global.nodeIP"):
            plan.plan([], "default", "kubecube")
        core = self.preview("pivot-core", {"global": {"nodeIP": "192.0.2.10"}})
        self.assertIn("http://192.0.2.10:30080", core)
        self.assertIn("pivot-managed", core)
        self.assertNotIn("member registration", core)
        full = self.preview("pivot-full", {
            "frontend": {"tls": {"enabled": True, "secretName": "tls", "httpsNodePort": 30678}},
            "global": {"nodeIP": "192.0.2.10", "storageClass": "fast"}, "agentenv": {"db": {"storageClassName": "slow"}}})
        self.assertIn("https://192.0.2.10:30678", full)
        self.assertIn("member registration", full)
        self.assertIn("pivot-full.yaml", full)
        self.assertIn("Postgres storage slow", full)
        self.assertIn("Tool storage fast", full)
        member = self.preview("member")
        self.assertIn("deployment/warden", member)
        self.assertNotIn("console http", member)
        self.assertNotIn("frontend:", member)

    def test_secret_and_registry_sources(self):
        changes = {"global": {"hub": {"registry": "mirror.example.org"},
                              "images": {"warden": "docker.io/test/warden:v1"},
                              "jwtSecret": "auto", "localKubeConfig": "sensitive-value"}}
        first = self.preview("pivot-core", changes, True)
        self.assertIn("JWT retain if present", first)
        self.assertIn("Local kubeconfig configured", first)
        self.assertIn("external docker.io", first)
        self.assertNotIn("sensitive-value", first)
        changes["global"].update(existingKubeconfigsSecret="external-secret",
                                 imageRegistryOverride="mirror.example.org/repo",
                                 certs={"mode": "custom"})
        second = self.preview("pivot-core", changes, True)
        self.assertIn("Certificate mode custom", second)
        self.assertIn("Local kubeconfig external reference", second)
        self.assertIn("target mirror.example.org", second)
        self.assertNotIn("external docker.io", second)
        self.assertNotIn("sensitive-value", second)

    def test_migrations_and_release_inventory(self):
        with tempfile.TemporaryDirectory() as directory:
            old = Path(directory) / "a"
            new = Path(directory) / "b"
            for folder, version in ((old, "v1"), (new, "v2")):
                folder.mkdir()
                (folder / "crd.yaml").write_text(yaml.safe_dump({
                    "kind": "CustomResourceDefinition", "metadata": {"name": "sample"},
                    "spec": {"version": version}}), encoding="utf-8")
            self.assertEqual(list(plan.migrations(old, new)), ["Review migration before upgrade sample"])
        members = list(plan.members({"a": "1.0", "b": "2.0"}, "2.0"))
        self.assertIn("pending", members[0])
        self.assertIn("current", members[1])
        for name in ["warden", "kubecube"]:
            commands = list(plan.uninstall_commands([
                {"chart": "kubecube-1.1.42", "name": name, "namespace": "custom"}], "my-context"))
            self.assertEqual(commands, [f"helm uninstall {name} --namespace custom --kube-context my-context"])

    def test_uninstall_checks_every_webhook_before_backend_removal(self):
        name = "warden-validating-webhook-configuration"
        target = {"service": {"name": "warden", "namespace": "custom"}}
        hooks = {"items": [{"metadata": {"name": name}, "webhooks": [{"clientConfig": target}]}]}
        for release in ("warden", "kubecube"):
            releases = [{"name": release, "chart": "kubecube-1.1.42", "namespace": "custom"}]
            self.assertEqual(list(plan.uninstall_commands(releases, "edge", hooks)), [
                f"kubectl --context edge delete validatingwebhookconfiguration {name}",
                f"helm uninstall {release} --namespace custom --kube-context edge"])
        with self.assertRaisesRegex(ValueError, "Multiple"):
            list(plan.uninstall_commands(releases * 2, "edge", hooks))
        for bad in ({"url": "https://example.invalid"},
                    {"service": {"name": "warden", "namespace": "elsewhere"}},
                    {"service": {"name": "another", "namespace": "custom"}}):
            hooks["items"][0]["webhooks"] = [{"clientConfig": target}, {"clientConfig": bad}]
            with self.assertRaisesRegex(ValueError, "mismatch"):
                list(plan.uninstall_commands(releases, "edge", hooks))

    @patch.dict("os.environ", {"EXPECTED_CUBE_CONTEXT": "cube", "KUBECONFIG": "fixture"})
    @patch("cube.preflight.subprocess.check_output", return_value="cube")
    def test_guard(self, context):
        with patch.object(preflight, "helm") as helm:
            for chart, revision in [("kubecube-1.1.42", 32), ("kubecube-1.1.47", 31)]:
                helm.return_value = [{"status": "deployed", "name": "kubecube",
                                      "namespace": "kubecube-system", "chart": chart, "revision": revision}]
                with self.assertRaisesRegex(SystemExit, "Layered"):
                    preflight.main()
                self.assertEqual(helm.call_count, 1)
                helm.reset_mock()
            with patch.object(preflight, "VALUES", Path("missing-overlays")):
                with self.assertRaisesRegex(SystemExit, "Missing"):
                    preflight.main()
            context.return_value = "wrong"
            with self.assertRaisesRegex(SystemExit, "mismatch"):
                preflight.main()
            helm.assert_not_called()


if __name__ == "__main__":
    unittest.main()
