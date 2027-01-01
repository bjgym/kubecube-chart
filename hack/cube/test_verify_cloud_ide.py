"""Offline regression checks for the direct Cube Cloud IDE chart."""

from contextlib import redirect_stdout
from copy import deepcopy
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import yaml

sys.path.insert(0, str(Path(__file__).resolve().parent))
import verify_cloud_ide as check


ENTRY = '<script type="module" src="/assets/index-FJ2a_9.js"></script>'
BUNDLE = "agentenv-cloud-ide- /ide/vscode/start /ide/vscode/stop /ide/vscode/ticket"
CHART = Path(__file__).resolve().parents[2]
HARDENED_SECURITY_CONTEXT = {
    "runAsNonRoot": True,
    "runAsUser": 1000,
    "allowPrivilegeEscalation": False,
    "readOnlyRootFilesystem": True,
    "capabilities": {"drop": ["ALL"]},
    "seccompProfile": {"type": "RuntimeDefault"},
}
PREWARM_RESOURCES = {
    "requests": {"cpu": "5m", "memory": "16Mi"},
    "limits": {"cpu": "50m", "memory": "64Mi"},
}


class FrontendAssets(unittest.TestCase):
    def test_only_the_active_entrypoint_counts(self):
        files = {"index.html": ENTRY, "assets/index-FJ2a_9.js": BUNDLE, "assets/index-old.js": BUNDLE}
        check.verify_frontend(files.__getitem__)
        for marker in BUNDLE.split():
            with self.subTest(missing=marker), self.assertRaisesRegex(SystemExit, "frontend"):
                files["assets/index-FJ2a_9.js"] = BUNDLE.replace(marker, "")
                check.verify_frontend(files.__getitem__)

    def test_reject_unexpected_asset_without_requesting_it(self):
        for ref in ("https://example.invalid/main.js", "/other/index-App.js", "/assets/../index-App.js",
                    "/assets/index-App.js?private=1", "//example.invalid/assets/index-App.js"):
            with self.subTest(ref=ref), self.assertRaisesRegex(SystemExit, "entrypoint"):
                check.verify_frontend({"index.html": ENTRY.replace("/assets/index-FJ2a_9.js", ref)}.__getitem__)

    def test_tls_service_rewrites_entrypoint(self):
        prefix = "/api/v1/namespaces/kubecube-system/services/https:frontend-nodeport:https/proxy/"
        html = ENTRY.replace('src="/', 'crossorigin="" src="' + prefix)
        with patch.object(check, "run", side_effect=[html, BUNDLE]) as run:
            check.verify_served_frontend("reviewed", {"ports": [{"name": "http"}, {"name": "https"}]})
        self.assertEqual([c.args[-1] for c in run.call_args_list], [prefix + "index.html", prefix + "assets/index-FJ2a_9.js"])


def deployment(name, container, image):
    return {
        "kind": "Deployment", "metadata": {"name": name, "generation": 2},
        "spec": {"replicas": 1, "template": {"spec": {
            "containers": [{"name": container, "image": image}],
        }}},
        "status": {"observedGeneration": 2, "replicas": 1, "readyReplicas": 1,
                   "updatedReplicas": 1, "availableReplicas": 1},
    }


class VerifyCloudIDE(unittest.TestCase):
    def setUp(self):
        keys = ("frontend", "agentenv", "envd", "agentenvRuntimeUbuntu", "agentenvIdeVscode")
        images = {k: f"registry.example/{k.lower()}:v1@sha256:{i:064x}" for i, k in enumerate(keys)}
        self.agent = {"toolsInitImage": images["agentenv"], "toolsRuntimeImage": images["agentenvRuntimeUbuntu"],
                      "cloudIDE": {"enabled": True}}
        self.overlay = {"global": {"images": images}, "agentenv": self.agent}
        main = deployment("agentenv", "agentenv", images["agentenv"])
        self.env = main["spec"]["template"]["spec"]["containers"][0]["env"] = [
            {"name": "AGENTENV_CLOUD_IDE_ENABLED", "value": "true"},
            {"name": "AGENTENV_CLOUD_IDE_DOMAIN", "value": ""},
            {"name": "ENVD_IMAGE", "value": images["envd"]},
            {"name": "AGENTENV_RUNTIME_IMAGE", "value": images["agentenvRuntimeUbuntu"]},
            {"name": "IDE_VSCODE_IMAGE", "value": images["agentenvIdeVscode"]},
            {"name": "AGENTENV_ASSISTANT_IMAGE", "value": images["agentenv"]},
        ]
        self.rendered = deepcopy(main)
        self.env[1].pop("value")
        tools = deployment("agentenv-tools", "agentenv-tools", images["agentenvRuntimeUbuntu"])
        self.init = {"name": "export-tool-source", "image": images["agentenv"]}
        tools["spec"]["template"]["spec"]["initContainers"] = [self.init]
        self.items = [main, tools, deployment("frontend", "nginx", images["frontend"])]

    def verify(self):
        check.verify(self.items, self.overlay, self.rendered)

    def test_disabled_overlay_and_missing_domain(self):
        self.verify()
        self.agent["cloudIDE"]["enabled"] = False
        with self.assertRaisesRegex(SystemExit, "cloudIDE.enabled"):
            self.verify()
        self.agent["cloudIDE"]["enabled"] = True
        self.env.pop(1)
        with self.assertRaisesRegex(SystemExit, "CLOUD_IDE_DOMAIN"):
            self.verify()

    def test_image_drift(self):
        for e in self.env[2:]:
            with self.subTest(name=e["name"]), patch.dict(e, value="wrong"):
                with self.assertRaisesRegex(SystemExit, e["name"]):
                    self.verify()
        with patch.dict(self.init, image="wrong"), self.assertRaisesRegex(SystemExit, "toolsInitImage"):
            self.verify()
        with patch.dict(self.agent, toolsRuntimeImage="wrong"), self.assertRaisesRegex(SystemExit, "toolsRuntimeImage"):
            self.verify()
        self.items.pop()
        with self.assertRaisesRegex(SystemExit, "frontend"):
            self.verify()

    def test_unpinned_overlay_even_when_matching(self):
        unpinned = "registry.example/frontend:v1"
        self.overlay["global"]["images"]["frontend"] = unpinned
        self.items[2]["spec"]["template"]["spec"]["containers"][0]["image"] = unpinned
        with self.assertRaisesRegex(SystemExit, "frontend/nginx"):
            self.verify()

    def test_rollout(self):
        main = self.items[0]
        for field, value in (("replicas", 2), ("readyReplicas", 0), ("updatedReplicas", 0),
                             ("observedGeneration", 1), ("availableReplicas", 0)):
            with self.subTest(field=field), patch.dict(main["status"], {field: value}):
                with self.assertRaisesRegex(SystemExit, "rollout agentenv"):
                    self.verify()
        main["spec"]["replicas"] = 0
        main["status"] = {"observedGeneration": 2}
        with self.assertRaisesRegex(SystemExit, "rollout agentenv"):
            self.verify()

    def test_statefulset_revision(self):
        db = deployment("postgres", "db", "db")
        db["kind"] = "StatefulSet"
        db["status"].update(currentReplicas=1, currentRevision="a", updateRevision="b")
        self.items.append(db)
        with self.assertRaisesRegex(SystemExit, "rollout postgres"):
            self.verify()
        db["status"]["currentRevision"] = "b"
        self.verify()

    @patch.object(subprocess, "check_output", return_value="other")
    def test_context_before_network(self, command):
        for expected, count in (("", 0), ("reviewed", 1)):
            with patch.dict(os.environ, EXPECTED_CUBE_CONTEXT=expected), self.assertRaises(SystemExit):
                check.main()
            self.assertEqual(command.call_count, count)
        self.assertEqual(command.call_args.args[0], ("kubectl", "config", "current-context"))

    @patch.dict(os.environ, EXPECTED_CUBE_CONTEXT="reviewed")
    @patch.object(subprocess, "check_output")
    def test_release_and_query_scope(self, command):
        release = {"name": "kubecube", "chart": "kubecube-1.2.3", "namespace": "kubecube-system",
                   "status": "deployed", "revision": "123"}
        chart = {"name": "kubecube", "version": "1.2.3"}
        with patch.object(check.Path, "read_text", side_effect=[yaml.safe_dump(chart), yaml.safe_dump(self.overlay)]):
            command.side_effect = ["reviewed\n", json.dumps([release]), yaml.safe_dump(self.rendered),
                                   json.dumps({"items": self.items}), ENTRY, BUNDLE, json.dumps([release])]
            with redirect_stdout(io.StringIO()) as out:
                check.main()
        self.assertIn("revision 123", out.getvalue())
        _, helm, template, get, entry, bundle, final = [c.args[0] for c in command.call_args_list]
        self.assertEqual(final, helm)
        prefix = "/api/v1/namespaces/kubecube-system/services/frontend-nodeport:http/proxy/"
        for call, path in ((entry, "index.html"), (bundle, "assets/index-FJ2a_9.js")):
            self.assertEqual(call, ("kubectl", "--context", "reviewed", "get", "--raw", prefix + path))
        self.assertEqual(helm[:4], ("helm", "list", "--kube-context", "reviewed"))
        self.assertEqual(template[:2], ("helm", "template"))
        self.assertEqual(get, ("kubectl", "--context", "reviewed", "--namespace", "kubecube-system",
                               "get", "deployments,statefulsets", "-o", "json"))
        release["status"] = "pending-upgrade"
        command.side_effect = ["reviewed", json.dumps([release])]
        with self.assertRaisesRegex(SystemExit, "kubecube release"):
            check.main()

    @patch.dict(os.environ, EXPECTED_CUBE_CONTEXT="reviewed")
    @patch.object(check, "run")
    def test_reject_upgrade_during_frontend_check(self, command):
        release = {"name": "kubecube", "chart": "kubecube-1.2.3", "namespace": "kubecube-system",
                   "status": "deployed", "revision": "123"}
        chart = {"name": "kubecube", "version": "1.2.3"}
        command.side_effect = ["reviewed", json.dumps([release]), yaml.safe_dump(self.rendered),
                               json.dumps({"items": self.items}), ENTRY, BUNDLE,
                               json.dumps([{**release, "revision": "124"}])]
        with patch.object(check.Path, "read_text", side_effect=[yaml.safe_dump(chart), yaml.safe_dump(self.overlay)]):
            with self.assertRaisesRegex(SystemExit, "revision changed"):
                check.main()

    @patch.dict(os.environ, EXPECTED_CUBE_CONTEXT="reviewed")
    @patch.object(subprocess, "check_output")
    def test_omit_raw_errors(self, command):
        command.side_effect = ["reviewed", subprocess.CalledProcessError(1, "helm", stderr="sensitive")]
        with self.assertRaises(SystemExit) as error:
            check.main()
        self.assertEqual(str(error.exception), "Cloud IDE check failed: helm")


class IDEPrewarmChart(unittest.TestCase):
    def render(self, cloud_ide_enabled=True, vscode_enabled=True, prewarm=None, agentenv=None):
        values = {
            "global": {"componentsEnable": {"kubecube": "true", "agentenv": "true"}},
            "agentenv": {
                "cloudIDE": {
                    "enabled": cloud_ide_enabled,
                    "providers": {"vscode": {"enabled": vscode_enabled}},
                    "prewarm": prewarm if prewarm is not None else {"enabled": False},
                }
            },
        }
        if agentenv:
            values["agentenv"].update(agentenv)
        with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False) as handle:
            yaml.safe_dump(values, handle)
            path = handle.name
        try:
            output = subprocess.check_output(
                ["helm", "template", "prewarm", str(CHART), "-n", "kubecube-system", "-f", path],
                text=True, stderr=subprocess.PIPE)
        finally:
            os.unlink(path)
        return [doc for doc in yaml.safe_load_all(output) if isinstance(doc, dict)]

    def daemonsets(self, docs):
        return [doc for doc in docs if doc.get("kind") == "DaemonSet"
                and doc.get("metadata", {}).get("name") == "agentenv-ide-prewarm"]

    def test_default_is_absent(self):
        self.assertFalse(self.daemonsets(self.render()))

    def test_enabled_daemonset_is_hardened_and_matches_ide_image(self):
        docs = self.render(prewarm={"enabled": True})
        matches = self.daemonsets(docs)
        self.assertEqual(len(matches), 1)
        daemonset = matches[0]
        self.assertEqual(daemonset["metadata"]["namespace"], "kubecube-system")
        self.assertEqual(daemonset["metadata"]["labels"], {
            "app": "agentenv-ide-prewarm",
            "kubecube.io/app": "agentenv",
            "agentenv.kubecube.io/role": "ide-prewarm",
        })
        pod = daemonset["spec"]["template"]["spec"]
        self.assertIs(pod["automountServiceAccountToken"], False)
        init = pod["initContainers"][0]
        self.assertEqual(init["name"], "prewarm-ide-vscode")
        self.assertIn("agentenv-ide-vscode:", init["image"])
        self.assertEqual(init["command"], ["sh", "-c", "exit 0"])
        self.assertEqual(init["securityContext"], HARDENED_SECURITY_CONTEXT)
        self.assertEqual(init["resources"], PREWARM_RESOURCES)
        hold = pod["containers"][0]
        self.assertEqual(hold["name"], "hold")
        self.assertTrue(hold["image"].endswith("/busybox:1.36"))
        self.assertEqual(
            hold["command"],
            ["sh", "-c", "trap 'exit 0' TERM INT; while true; do sleep 3600 & wait $!; done"])
        self.assertEqual(hold["securityContext"], HARDENED_SECURITY_CONTEXT)
        self.assertEqual(hold["resources"], PREWARM_RESOURCES)
        deployment = next(doc for doc in docs if doc.get("kind") == "Deployment"
                          and doc["metadata"]["name"] == "agentenv")
        env = {item["name"]: item.get("value")
               for item in deployment["spec"]["template"]["spec"]["containers"][0]["env"]}
        self.assertEqual(init["image"], env["IDE_VSCODE_IMAGE"])

    def test_ide_image_override_is_resolved(self):
        override = "registry.example/ide-vscode:custom"
        docs = self.render(prewarm={"enabled": True}, agentenv={"ideVscodeImage": override})
        daemonset = self.daemonsets(docs)[0]
        self.assertEqual(daemonset["spec"]["template"]["spec"]["initContainers"][0]["image"], override)
        deployment = next(doc for doc in docs if doc.get("kind") == "Deployment"
                          and doc["metadata"]["name"] == "agentenv")
        env = {item["name"]: item.get("value")
               for item in deployment["spec"]["template"]["spec"]["containers"][0]["env"]}
        self.assertEqual(env["IDE_VSCODE_IMAGE"], override)

    def test_disabled_cloud_ide_or_vscode_is_absent(self):
        self.assertFalse(self.daemonsets(self.render(cloud_ide_enabled=False, prewarm={"enabled": True})))
        self.assertFalse(self.daemonsets(self.render(vscode_enabled=False, prewarm={"enabled": True})))

    def test_omitted_cloud_ide_subkeys_do_not_fail(self):
        docs = self.render(agentenv={"cloudIDE": None})
        self.assertFalse(self.daemonsets(docs))

    def test_node_selector_and_tolerations_are_propagated(self):
        node_selector = {"kubernetes.io/os": "linux", "pool": "ide"}
        tolerations = [{"key": "dedicated", "operator": "Equal", "value": "ide", "effect": "NoSchedule"}]
        docs = self.render(prewarm={
            "enabled": True,
            "nodeSelector": node_selector,
            "tolerations": tolerations,
        })
        pod = self.daemonsets(docs)[0]["spec"]["template"]["spec"]
        self.assertEqual(pod["nodeSelector"], node_selector)
        self.assertEqual(pod["tolerations"], tolerations)


if __name__ == "__main__":
    unittest.main()
