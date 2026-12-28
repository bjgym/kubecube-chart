"""Offline regression checks for the shared runtime service identity."""

import io
import os
from pathlib import Path
import tarfile
import tempfile
import json
import subprocess
import unittest
from unittest.mock import patch

import yaml

import preflight


@patch.dict(os.environ, {"KUBECONFIG": "test", "EXPECTED_CUBE_CONTEXT": "reviewed",
                         "HELM_KUBECONTEXT": "reviewed", "HELM_KUBEAPISERVER": ""})
class CompatibilityGuardTest(unittest.TestCase):
    @patch.object(subprocess, "check_output", return_value="reviewed")
    def test_packaged_identity_and_overlay(self, _):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            wrong = root / "kubecube-1.1.49-cube.13.tgz"
            info = tarfile.TarInfo("kubecube/Chart.yaml")
            data = b"name: kubecube\nversion: 1.1.49-cube.7\n"
            info.size = len(data)
            with tarfile.open(wrong, "w:gz") as archive:
                archive.addfile(info, io.BytesIO(data))
            with patch.object(preflight, "CHART", wrong), self.assertRaisesRegex(SystemExit, "1.1.49-cube.13.*Layered"):
                preflight.main()
            with patch.object(preflight, "VALUES", root):
                for folder in ["profiles", "envs"]:
                    (root / folder).mkdir()
                (root / "profiles/pivot-full.yaml").write_text("{}", encoding="utf-8")
                (root / "envs/cube.yaml").write_text("{}", encoding="utf-8")
                with self.assertRaisesRegex(SystemExit, "overlays.*Layered"):
                    preflight.main()

    @patch.object(subprocess, "check_output", return_value="reviewed")
    def test_conflicting_helm_target(self, _):
        for key in ["HELM_KUBECONTEXT", "HELM_KUBEAPISERVER"]:
            with patch.dict(os.environ, {key: "other"}), self.assertRaisesRegex(SystemExit, "target.*Layered"):
                preflight.main()

    @patch.object(subprocess, "check_output", return_value="reviewed")
    @patch.object(preflight, "helm")
    def test_release_guard(self, helm, _):
        release = {"name": "kubecube", "namespace": "kubecube-system", "status": "deployed",
                   "chart": "kubecube-1.1.49-cube.1", "revision": "59"}
        for change in [{"status": "failed"}, {"namespace": "other"}, {"name": "other"},
                       {"revision": "bad"}, {"revision": 58}, {"chart": "kubecube-1.1.46"},
                       {"chart": "kubecube-1.1.49-cube.2.wp5.ai.unknown"}]:
            helm.return_value = [{**release, **change}]
            with self.assertRaisesRegex(SystemExit, "Layered"):
                preflight.main()
            self.assertEqual(helm.call_count, 1)
            helm.reset_mock()
        for chart in ("kubecube-1.1.48", "kubecube-1.1.49-cube.1", "kubecube-1.1.49-cube.2",
                      "kubecube-1.1.49-cube.2.wp5.ai.d9bf7b0",
                      "kubecube-1.1.49-cube.2.wp5.ai.d9bf7b0.front.9fa4e65",
                      "kubecube-1.1.49-cube.3", "kubecube-1.1.49-cube.4", "kubecube-1.1.49-cube.5",
                      "kubecube-1.1.49-cube.6", "kubecube-1.1.49-cube.7", "kubecube-1.1.49-cube.8",
                      "kubecube-1.1.49-cube.9", "kubecube-1.1.49-cube.10", "kubecube-1.1.49-cube.11", "kubecube-1.1.49-cube.12", "kubecube-1.1.49-cube.13"):
            with self.subTest(chart=chart):
                helm.return_value = [{**release, "chart": chart}]
                with self.assertRaisesRegex(SystemExit, "hide-secret"):
                    preflight.main()
                self.assertEqual(helm.call_count, 1)
                helm.reset_mock()

    @patch.object(subprocess, "check_output")
    def test_dry_run_and_pinned_context(self, output):
        release = {"name": "kubecube", "namespace": "kubecube-system", "status": "deployed",
                   "chart": "kubecube-1.1.49-cube.4", "revision": 59}
        output.side_effect = ["reviewed", json.dumps([release]), "--atomic --dry-run --hide-secret",
                              b"arm64", json.dumps({**release, "version": 59, "manifest": "sensitive"})]
        with self.assertRaisesRegex(SystemExit, "dry-run.*Layered"), patch("sys.stderr", new_callable=io.StringIO) as err:
            preflight.main()
        self.assertIn("AMD64", err.getvalue())
        command = output.call_args[0][0]
        self.assertEqual(Path(command[3]).name, "kubecube-1.1.49-cube.13.tgz")
        self.assertIn("--hide-secret", command)
        self.assertIn("--dry-run=server", command)
        self.assertIn("--reuse-values", command)
        self.assertIn("--no-hooks", command)
        self.assertEqual(command[command.index("--kube-context")+1], "reviewed")
        self.assertIn("pivot-full.yaml", command[command.index("-f")+1])
        self.assertIn("cube.yaml", command[command.index("-f")+3])

    @patch.object(subprocess, "run")
    def test_image_failure_is_actionable_and_sanitized(self, run):
        run.return_value = subprocess.CompletedProcess(
            ["skopeo"], 1, stderr=b"unauthorized: sensitive")
        self.assertEqual(preflight.check("registry.example.invalid/cube:1"), "registry authentication required")
        command = run.call_args[0][0]
        self.assertEqual(command[command.index("--override-arch") + 1], "amd64")
        self.assertIn("inspect", command)
        run.return_value.stderr = b"Error connecting to registry: EOF"
        self.assertIn("EOF", preflight.check("registry.example.invalid/cube:1"))

    @patch.object(preflight, "check", return_value=None)
    @patch.object(preflight, "check_agentenv")
    @patch.object(preflight, "warn_architecture")
    @patch.object(preflight, "check_helm_support")
    @patch.object(preflight, "check_target")
    @patch.object(preflight, "helm")
    def test_only_successful_checks_allow_continuation(self, helm, _target, _support, _nodes, identity, check):
        manifest = yaml.safe_dump({"kind": "Deployment", "spec": {"template": {"spec": {
            "containers": [{"image": "example.invalid/test:v1"}],
        }}}})
        for chart, revision, version in (
            ("kubecube-1.1.49-cube.2.wp5.ai.d9bf7b0.front.9fa4e65", "64", 65),
            ("kubecube-1.1.49-cube.8", "69", 70),
            ("kubecube-1.1.49-cube.9", "70", 71),
            ("kubecube-1.1.49-cube.10", "71", 72),
            ("kubecube-1.1.49-cube.11", "72", 73),
            ("kubecube-1.1.49-cube.12", "73", 74),
        ):
            current = {"name": "kubecube", "namespace": "kubecube-system", "status": "deployed",
                       "chart": chart, "revision": revision}
            simulated = {**current, "version": version, "manifest": manifest}
            for problem, result in [(None, 0), ("registry connection closed before response (EOF)", 1)]:
                with self.subTest(chart=chart, problem=problem), patch("sys.stderr", new_callable=io.StringIO) as err:
                    helm.side_effect = [[current], simulated]
                    check.return_value = problem
                    self.assertEqual(preflight.main(), result)
                    if result:
                        self.assertIn("Layered", err.getvalue())
                    identity.assert_called_with(manifest)
                    check.assert_called_with("example.invalid/test:v1")

    @patch.object(subprocess, "check_output", side_effect=subprocess.CalledProcessError(1, ["helm"], stderr=b"sensitive"))
    def test_helm_error_omits_output(self, _):
        with self.assertRaises(SystemExit) as error:
            preflight.helm("upgrade")
        self.assertNotIn("sensitive", str(error.exception))
        self.assertIn("Layered", str(error.exception))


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


class ImagePinsTest(unittest.TestCase):
    @patch.object(subprocess, "run")
    def test_inspect_uses_immutable_digest(self, run):
        run.return_value = subprocess.CompletedProcess(
            ["skopeo"], 0, stdout=b'{"os":"linux","architecture":"amd64"}')
        digest = "@sha256:" + "a" * 64
        self.assertIsNone(preflight.check("example.invalid:5000/test/cube:old" + digest))
        self.assertEqual(run.call_args[0][0][-1], "docker://example.invalid:5000/test/cube" + digest)

    def test_five_pins_and_reused_overrides(self):
        root = preflight.VALUES.parent
        overlay = yaml.safe_load((preflight.VALUES / "envs/cube.yaml").read_text())
        pins = overlay["global"]["images"]
        expected = {"kubecube": pins["kubecube"], "kubecube-mcp": pins["mcp"], "frontend": pins["frontend"],
                    "agentenv": pins["agentenv"], "agentenv-tools": overlay["agentenv"]["toolsInitImage"]}
        for chart in (preflight.CHART, root):
            with self.subTest(chart=chart), tempfile.TemporaryDirectory() as directory:
                reused = Path(directory) / "old.yaml"
                reused.write_text(yaml.safe_dump({
                    "frontend": {"image": "localhost/old:v1"},
                    "agentenv": {"image": "localhost/old:v1", "toolsInitImage": "localhost/old:v1"},
                    "global": {"images": {key: "localhost/old:v1" for key in ("kubecube", "mcp", "frontend", "agentenv")}},
                }))
                args = ["helm", "template", "kubecube", str(chart), "-n", "kubecube-system",
                        "-f", str(root / "values.yaml"), "-f", str(reused),
                        "-f", str(preflight.VALUES / "profiles/pivot-full.yaml"),
                        "-f", str(preflight.VALUES / "envs/cube.yaml")]
                docs = yaml.safe_load_all(subprocess.check_output(args, stderr=subprocess.PIPE))
                images = {}
                for doc in docs:
                    if not doc or doc["kind"] != "Deployment":
                        continue
                    name = doc["metadata"]["name"]
                    if name in expected:
                        field = "initContainers" if name == "agentenv-tools" else "containers"
                        images[name] = doc["spec"]["template"]["spec"][field][0]["image"]
                        if name == "agentenv-tools" and chart == preflight.CHART:
                            runtime = doc["spec"]["template"]["spec"]["containers"][0]["image"]
                            self.assertEqual(runtime, overlay["agentenv"]["toolsRuntimeImage"])
                self.assertEqual(images, expected)
                for image in images.values():
                    self.assertRegex(image, r"^docker-hub\.gitee\.work/gitee-test/\w+:main-[a-f0-9]+(?:-wp5)?@sha256:[a-f0-9]{64}$")
                if chart == preflight.CHART:
                    for key in ("frontend.image", "agentenv.image", "agentenv.toolsInitImage",
                                "global.images.kubecube", "global.images.mcp"):
                        result = subprocess.run(args + ["--set", key + "=localhost/old:v1"], capture_output=True)
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn(b"image differs from the package", result.stderr)


class NetworkProfileTest(unittest.TestCase):
    def test_cube_overlay_selects_calico(self):
        for chart in (preflight.CHART, preflight.VALUES.parent):
            with self.subTest(chart=chart):
                manifest = render(chart, "--show-only", "templates/netmgmt/deployment.yaml", managed=False)
                profiles = [
                    env["value"]
                    for doc in yaml.safe_load_all(manifest)
                    if doc and doc["kind"] == "Deployment" and doc["metadata"]["name"] == "netmgmt"
                    for container in doc["spec"]["template"]["spec"]["containers"]
                    for env in container.get("env", [])
                    if env["name"] == "NETMGMT_POLICY_PROFILE"
                ]
                self.assertEqual(profiles, ["calico"])


class AgentEnvTest(unittest.TestCase):
    def test_cube_overlay_preserves_ai_sources_on_upgrade(self):
        defaults = yaml.safe_load((preflight.VALUES.parent / "values.yaml").read_text())
        self.assertEqual(defaults["agentenv"]["local"]["aiSourceNamespaces"], [])
        for chart in (preflight.CHART, preflight.VALUES.parent):
            with self.subTest(chart=chart):
                manifest = render(chart)
                deploy, = [doc for doc in yaml.safe_load_all(manifest) if doc and doc["kind"] == "Deployment"]
                env = deploy["spec"]["template"]["spec"]["containers"][0]["env"]
                for key, value in (("AGENTENV_LOCAL_NAMESPACE", "agentenv-workloads"),
                                   ("AGENTENV_AI_SOURCE_NAMESPACES", "mesh-runtime")):
                    self.assertEqual([item.get("value") for item in env if item["name"] == key], [value])

    def test_ai_pool_sources(self):
        for chart in (preflight.CHART, preflight.VALUES.parent):
            with self.subTest(chart=chart):
                manifest = render(chart, "--set-json",
                                  'agentenv.local.aiSourceNamespaces=["mesh-runtime","project-b"]')
                docs = list(yaml.safe_load_all(manifest))
                deploy, = [d for d in docs if d["kind"] == "Deployment"]
                env = deploy["spec"]["template"]["spec"]["containers"][0]["env"]
                self.assertEqual([item.get("value") for item in env if item["name"] == "AGENTENV_AI_SOURCE_NAMESPACES"],
                                 ["mesh-runtime,project-b"])
                self.assertFalse(any(d["kind"] in ("Role", "RoleBinding")
                                     and d["metadata"]["namespace"] == "project-b" for d in docs))
                empty = render(chart, "--set-json", "agentenv.local.aiSourceNamespaces=[]")
                self.assertNotIn("AGENTENV_AI_SOURCE_NAMESPACES", empty)
                with patch.object(subprocess, "run") as get_namespace:
                    with self.assertRaisesRegex(SystemExit, "AGENTENV_AI_SOURCE_NAMESPACES"):
                        preflight.check_agentenv(manifest)
                    with self.assertRaisesRegex(SystemExit, "AGENTENV_AI_SOURCE_NAMESPACES"):
                        preflight.check_agentenv(empty)
                    get_namespace.assert_not_called()
                    with patch.object(Path, "read_text", return_value='{"agentenv":{"local":{"aiSourceNamespaces":["mesh-runtime","project-b"]}}}'):
                        with self.assertRaisesRegex(SystemExit, "AGENTENV_AI_SOURCE_NAMESPACES"):
                            preflight.check_agentenv(empty)
                        preflight.check_agentenv(manifest)

    def test_invalid_ai_pool_sources(self):
        for names in ('"mesh-runtime"', '[1]', '["*"]', '["mesh","mesh"]', '["kube-system"]',
                      '["kubecube-system"]', '["agentenv-workloads"]', '["agentenv-isolated-0"]'):
            with self.subTest(names=names), self.assertRaises(subprocess.CalledProcessError) as error:
                render(preflight.CHART, "--set-json", "agentenv.local.aiSourceNamespaces=" + names)
            self.assertIn("aiSourceNamespaces", error.exception.stderr)

    def test_cube_preserves_other_templates(self):
        previous = preflight.HERE / "kubecube-1.1.49-cube.12.tgz"
        overlay = yaml.safe_load((preflight.VALUES / "envs/cube.yaml").read_text())
        images = overlay["global"]["images"]
        with tarfile.open(previous) as old, tarfile.open(preflight.CHART) as current:
            self.assertEqual(old.getnames(), current.getnames())
            for path in old.getnames():
                expected = old.extractfile(path).read()
                if path == "kubecube/Chart.yaml":
                    expected = expected.replace(b"version: 1.1.49-cube.12", b"version: 1.1.49-cube.13")
                elif path == "kubecube/templates/frontend/nginx-configmap.yaml":
                    start = expected.index(b"location = /mcp {")
                    end = expected.index(b"\n}", start)
                    source = (preflight.VALUES.parent / "templates/frontend/nginx-configmap.yaml").read_text().encode()
                    begin = source.index(b"location = /mcp {")
                    block = source[begin:source.index(b"\n}", begin)]
                    self.assertIn(b"client_max_body_size 4m;", block)
                    self.assertIn(b"proxy_read_timeout 370s;", block)
                    expected = expected[:start] + block + expected[end:]
                elif path == "kubecube/templates/cube-image-pins.yaml":
                    for image, override, ref in (
                        ("frontend", ".Values.frontend.image", images["frontend"]),
                        ("kubecube", '""', images["kubecube"]),
                        ("mcp", '""', images["mcp"]),
                        ("agentenv", ".Values.agentenv.image", images["agentenv"]),
                        ("agentenv", ".Values.agentenv.toolsInitImage", overlay["agentenv"]["toolsInitImage"]),
                    ):
                        marker = f'.Values.global.images.{image} "override" {override} "root" .)) "'.encode()
                        self.assertEqual(expected.count(marker), 1)
                        start = expected.index(marker) + len(marker)
                        end = expected.index(b'"', start)
                        expected = expected[:start] + ref.encode() + expected[end:]
                self.assertTrue(expected == current.extractfile(path).read(), path)

    def test_external_secret(self):
        for chart in (preflight.CHART, preflight.VALUES.parent):
            with self.subTest(chart=chart):
                manifest = render(chart, "--set", "agentenv.cubeServiceAccount.existingSecret=external",
                                  managed=False)
                self.assertFalse("agentenv-orchestrator-token" in manifest)
                self.assertNotIn("AGENTENV_AI_SOURCE_NAMESPACES", manifest)
                with patch.object(subprocess, "check_output", return_value=b"ok"):
                    preflight.check_agentenv(manifest)
                    with self.assertRaisesRegex(SystemExit, "required Secret key"):
                        preflight.check_agentenv(manifest.replace("CUBE_SERVICE_SECRET_KEY", "OTHER"))
                with patch.object(subprocess, "check_output", return_value=b""):
                    with self.assertRaisesRegex(SystemExit, "missing or empty"):
                        preflight.check_agentenv(manifest)

    def test_managed_identity_and_namespace_grants(self):
        expected_rules = [
            {"apiGroups": [""], "resources": ["services", "configmaps", "secrets", "persistentvolumeclaims"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": [""], "resources": ["pods"], "verbs": ["get", "list"]},
            {"apiGroups": [""], "resources": ["events"], "verbs": ["list"]},
            {"apiGroups": [""], "resources": ["pods/proxy"], "verbs": ["get", "create", "update"]},
            {"apiGroups": ["apps"], "resources": ["deployments", "statefulsets", "daemonsets"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": ["batch"], "resources": ["jobs"], "verbs": ["get", "list", "create", "patch", "delete"]},
            {"apiGroups": ["batch"], "resources": ["cronjobs"], "verbs": ["get", "create", "patch", "update", "delete"]},
            {"apiGroups": ["apps"], "resources": ["replicasets"], "verbs": ["list"]},
            {"apiGroups": ["discovery.k8s.io"], "resources": ["endpointslices"], "verbs": ["list"]},
            {"apiGroups": ["networking.k8s.io"], "resources": ["networkpolicies", "ingresses"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": ["app.kubecube.io"], "resources": ["agentenvironments"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": ["app.kubecube.io"], "resources": ["resourcegroups"], "verbs": ["get", "list"]},
        ]
        # The revision 59 compatibility package preserves mesh-runtime's prior
        # expanded grant (without the Observer additions in the main chart).
        compat_mesh_rules = [
            {"apiGroups": [""], "resources": ["services", "configmaps", "secrets", "persistentvolumeclaims"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": [""], "resources": ["pods"], "verbs": ["get", "list"]},
            {"apiGroups": [""], "resources": ["pods/proxy"], "verbs": ["get", "create", "update"]},
            {"apiGroups": ["apps"], "resources": ["deployments", "statefulsets", "daemonsets"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": ["batch"], "resources": ["jobs"], "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": ["networking.k8s.io"], "resources": ["networkpolicies", "ingresses"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": ["app.kubecube.io"], "resources": ["agentenvironments"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": ["app.kubecube.io"], "resources": ["resourcegroups"], "verbs": ["get", "list"]},
        ]
        # Other namespaces retain their original cleanup role.
        cleanup_rules = [
            {"apiGroups": ["app.kubecube.io"], "resources": ["agentenvironments"],
             "verbs": ["get", "create", "patch", "delete"]},
            {"apiGroups": [""], "resources": ["pods"], "verbs": ["list"]},
            {"apiGroups": [""], "resources": ["pods/proxy"], "verbs": ["get", "create", "update"]},
            {"apiGroups": [""], "resources": ["secrets", "configmaps"], "verbs": ["delete"]},
            {"apiGroups": ["apps"], "resources": ["deployments"], "verbs": ["delete"]},
            {"apiGroups": ["networking.k8s.io"], "resources": ["networkpolicies"], "verbs": ["delete"]},
        ]
        for chart in (preflight.CHART, preflight.VALUES.parent):
            for namespaces in (["mesh-runtime"], ["mesh-runtime", "second"], ["second"], []):
                with self.subTest(chart=chart, namespaces=namespaces):
                    manifest = render(chart, "--set-json",
                                      "agentenv.cubeServiceAccount.sharedNamespaces=" + json.dumps(namespaces))
                    docs = list(yaml.safe_load_all(manifest))
                    # values/envs/cube.yaml opts into the managed-identity AI pool;
                    # the managed User/Key/Secret above must remain alongside it.
                    self.assertIn("agentenv-orchestrator-token", manifest)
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
                            if kind == "Role":
                                if chart == preflight.CHART:
                                    expected = compat_mesh_rules if obj["metadata"]["namespace"] == "mesh-runtime" else cleanup_rules
                                else:
                                    expected = expected_rules
                                self.assertEqual(obj["rules"], expected)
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
    def test_cube_preserves_published_oci_catalog(self):
        for chart in (preflight.CHART, preflight.VALUES.parent):
            manifest = render_tool_source(chart)
            config = preflight.tool_source_config(manifest)
            boot = config["bootstrap"]
            self.assertEqual(boot["source"], "oci")
            self.assertEqual(boot["platforms"], ["linux/amd64"])
            self.assertEqual(boot["catalog"], "cube-m2-amd64-v1")
            self.assertEqual(boot["oci"]["repository"], "docker-hub.gitee.work/gitee-test/agentenv-mise")
            self.assertRegex(boot["oci"]["digest"], preflight.OCI_DIGEST)
            self.assertFalse(config.get("presets"))
            self.assertIn("oci", preflight.check_tool_source(manifest))

    def test_cube_values_keep_oci_and_amd64(self):
        manifest = render_tool_source(preflight.VALUES.parent)
        config = preflight.tool_source_config(manifest)
        self.assertEqual(config["bootstrap"]["source"], "oci")
        self.assertEqual(config["bootstrap"]["mode"], "online")
        self.assertEqual(config["bootstrap"]["platforms"], ["linux/amd64"])
        self.assertEqual(config["bootstrap"]["catalog"], "cube-m2-amd64-v1")
        self.assertEqual(config["bootstrap"]["oci"]["repository"], "docker-hub.gitee.work/gitee-test/agentenv-mise")
        self.assertRegex(config["bootstrap"]["oci"]["digest"], r"^sha256:[0-9a-f]{64}$")
        self.assertIn("oci", preflight.check_tool_source(manifest))

    def test_cube_1148_work_and_legacy_defaults(self):
        chart_1148 = preflight.HERE / "kubecube-1.1.48.tgz"
        overlay = yaml.safe_load((preflight.VALUES / "envs/cube.yaml").read_text())
        manifest = render(chart_1148)
        docs = [d for d in yaml.safe_load_all(manifest) if d]
        dep = next(d for d in docs if d["kind"] == "Deployment" and d["metadata"]["name"] == "agentenv")
        env = {e["name"]: e.get("value") for e in dep["spec"]["template"]["spec"]["containers"][0]["env"]}
        self.assertIn("AGENTENV_WORK_IMAGE", env)
        self.assertTrue(env["AGENTENV_WORK_IMAGE"].endswith(overlay["global"]["images"]["agentenvRuntimeWork"]))
        self.assertEqual(env["AGENTENV_BROWSER_DRAFT_URL"], "")
        self.assertNotIn("AGENTENV_DELIVERY_REGISTRIES", env)
        self.assertNotIn("AGENTENV_VERIFICATION_IMAGE", env)
        self.assertNotIn("ARTIFACT_SPOOL_DIR", env)

        # Simulate reusing legacy values that lack delivery/verification/work/archive.
        legacy = render(
            chart_1148,
            "--set", "agentenv.delivery=null,agentenv.verification=null,agentenv.work=null,agentenv.archive=null",
            managed=False,
        )
        legacy_dep = next(d for d in yaml.safe_load_all(legacy) if d and d["kind"] == "Deployment")
        legacy_env = {e["name"] for e in legacy_dep["spec"]["template"]["spec"]["containers"][0]["env"]}
        self.assertFalse(
            {"AGENTENV_WORK_IMAGE", "AGENTENV_BROWSER_DRAFT_URL", "AGENTENV_DELIVERY_REGISTRIES",
             "AGENTENV_VERIFICATION_IMAGE", "ARTIFACT_SPOOL_DIR", "S3_ENDPOINT"} & legacy_env
        )

        # Local namespace pool must stay preserved in the Cube compatibility package.
        local_manifest = render(
            chart_1148,
            "--set", "agentenv.cubeServiceAccount.create=false,agentenv.cubeServiceAccount.existingSecret=",
            managed=False,
        )
        local_dep = next(d for d in yaml.safe_load_all(local_manifest) if d and d["kind"] == "Deployment")
        local_env = {e["name"] for e in local_dep["spec"]["template"]["spec"]["containers"][0]["env"]}
        self.assertIn("AGENTENV_LOCAL_NAMESPACE_POOL", local_env)

    def test_cube_1148_changerequest_rbac_and_auth_mapping(self):
        root = preflight.VALUES.parent
        chart_1148 = preflight.HERE / "kubecube-1.1.48.tgz"
        manifest = subprocess.check_output([
            "helm", "template", "kubecube", str(chart_1148), "-n", "kubecube-system",
            "-f", str(root / "values.yaml"),
            "-f", str(preflight.VALUES / "profiles/pivot-full.yaml"),
            "-f", str(preflight.VALUES / "envs/cube.yaml"),
            "--set", "global.nodeIP=192.0.2.10,agentenv.mcpEnvironmentSecret.key=environment.key",
            "--set", "agentenv.local.enabled=true,agentenv.local.namespacePool[0]=agentenv-isolated-0",
            "--set", "agentenv.local.workspace.project=,agentenv.local.workspace.tenant=",
            "--set", "agentenv.local.pool.networkPolicy.enabled=false,agentenv.local.pool.quota.pods=10",
            "--set", "agentenv.local.pool.limitRange.default.cpu=100m",
            "--show-only", "templates/kubecube/auth-mapping-configmap.yaml",
            "--show-only", "templates/kubecube/rbac/buildin/platform-admin-ag.yaml",
            "--show-only", "templates/kubecube/rbac/buildin/project-admin-ag.yaml",
            "--show-only", "templates/kubecube/rbac/buildin/tenant-admin-ag.yaml",
        ], text=True, stderr=subprocess.PIPE)
        for sub in ("changerequests/approvals", "changerequests/cancel", "changerequests/land"):
            self.assertIn(sub, manifest)
        for perm in ("changerequests.approve:", "changerequests.cancel:", "changerequests.land:"):
            self.assertIn(perm, manifest)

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
